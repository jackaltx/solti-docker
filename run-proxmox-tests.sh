#!/usr/bin/env bash
#
# run-proxmox-tests.sh - Run a molecule scenario on Proxmox
#
# Fresh linked clone of the latest debian12/debian13 template, destroyed after the run
# (molecule/proxmox-clone). Adapted from solti-podman's runner.
#
# Usage:
#   ./run-proxmox-tests.sh
#   ./run-proxmox-tests.sh -d debian13 -s cyberchef,hashivault
#   ./run-proxmox-tests.sh -n <slot> -d debian13     # slots: CLONE_SLOTS_FILE (private)

cd "$(dirname "$(readlink -f "$0")")" || exit 1  # paths below are collection-relative

# Defaults
DISTRO="debian12"
SLOT=""  # default: clone_default_slot_docker (else clone_default_slot) in the slots file
# Where/how big each clone is: private slot file (topology + sizes), example in the repo
CLONE_SLOTS_FILE="${CLONE_SLOTS_FILE:-../solti-inventory/proxmox-clones.yml}"
[ -f "$CLONE_SLOTS_FILE" ] || CLONE_SLOTS_FILE="molecule/proxmox-clone/clone-slots.example.yml"
CLONE_DISTROS="debian12 debian13"  # Debian templates on the Proxmox node
SERVICES=""
# Every service in molecule/vars/services.yml (no Traefik/DNS on a fresh clone)
CLONE_SERVICES="cyberchef,it-tools,hashivault,redis,mongodb,rustfs,gitea,grafana,dozzle,ladder,freshrss"
OUTPUT_DIR="./verify_output"
DATE_STAMP=$(date +%Y%m%d-%H%M%S)

show_help() {
    cat << EOF
Usage: ${0##*/} [OPTIONS]
Run solti-docker's molecule proxmox-clone scenario: a fresh linked clone of the latest
Debian template on the slot's Proxmox node, prepared with playbooks/prepare-docker-host.yml,
destroyed after the run. Profile: docker_ingress=ports (no Traefik/DNS).

Options:
    -h, --help              Display this help and exit
    -d, --distro DISTRO    clone template: debian12 (default) or debian13
    -n, --slot SLOT        clone slot (node, VMID, IP, memory, cores, disk) from
                           \$CLONE_SLOTS_FILE (now: ${CLONE_SLOTS_FILE});
                           default: its clone_default_slot_docker. One run per slot at a time
    -s, --services SVCS    Comma-separated services to test
                           Default: ${CLONE_SERVICES}
                           Valid: see molecule/vars/services.yml

Examples:
    ${0##*/}                                # default services on debian12
    ${0##*/} -d debian13 -s cyberchef       # smoke test on debian13
EOF
}

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -d|--distro)
            DISTRO="$2"
            shift 2
            ;;
        -n|--slot|--node)
            SLOT="$2"
            shift 2
            ;;
        -s|--services)
            SERVICES="$2"
            shift 2
            ;;
        --services=*)
            SERVICES="${1#*=}"
            shift
            ;;
        *)
            echo "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# Validate services
SCENARIO="proxmox-clone"
SERVICES="${SERVICES:-$CLONE_SERVICES}"
{
    if [[ " $CLONE_DISTROS " != *" $DISTRO "* ]]; then
        echo "Unknown distro: $DISTRO ($CLONE_DISTROS)"; exit 1
    fi
    export CLONE_DISTRO="$DISTRO"
    # Resolve the slot from the slots file (molecule reads the same file via CLONE_SLOT)
    SLOT_INFO=$(python3 - "$CLONE_SLOTS_FILE" "$SLOT" <<'PY'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1]))
slots = data.get("clone_slots", {})
name = sys.argv[2] or data.get("clone_default_slot_docker") or data.get("clone_default_slot", "")
if name not in slots:
    sys.exit(f"Unknown slot '{name}' (have: {' '.join(slots)}) in {sys.argv[1]}")
s = slots[name]
missing = [k for k in ("node", "vmid", "ip", "gateway", "netmask", "memory", "cores", "disk") if k not in s]
if missing:
    sys.exit(f"Slot '{name}' is missing: {', '.join(missing)}")
print(name, s["node"], s["vmid"], s["ip"], s["memory"], s["cores"], s["disk"])
PY
    ) || exit 1
    read -r SLOT SLOT_NODE SLOT_VMID SLOT_IP SLOT_MEM SLOT_CORES SLOT_DISK <<< "$SLOT_INFO"
    export CLONE_SLOTS_FILE="$(readlink -f "$CLONE_SLOTS_FILE")" CLONE_SLOT="$SLOT"
    # Own molecule state per slot, so parallel runs don't reset each other
    export MOLECULE_EPHEMERAL_DIRECTORY="${HOME}/.ansible/tmp/molecule.proxmox-clone-${SLOT}"
    TEST_NAME="${SCENARIO}-${SLOT}-${DISTRO}"
}

valid_services=($(grep -oE '^  [a-z0-9_-]+:' molecule/vars/services.yml | tr -d ' :'))  # single source: molecule/vars/services.yml
IFS=',' read -ra SVCS_ARRAY <<< "$SERVICES"
for svc in "${SVCS_ARRAY[@]}"; do
    found=0
    for valid_svc in "${valid_services[@]}"; do
        if [ "$svc" = "$valid_svc" ]; then
            found=1
            break
        fi
    done
    if [ $found -eq 0 ]; then
        echo "Error: Invalid service '$svc'"
        echo "Valid services: ${valid_services[*]}"
        exit 1
    fi
done

mkdir -p "$OUTPUT_DIR"
LOG_FILE="${OUTPUT_DIR}/${TEST_NAME}-test-${DATE_STAMP}.out"

export MOLECULE_SERVICES="$SERVICES"
# Run record (molecule/shared/run-record): one run_id for every platform in this run
RUN_STARTED="${RUN_STARTED:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
RUN_ID="${RUN_ID:-solti-docker-$(date -u -d "$RUN_STARTED" +%Y%m%dT%H%M%SZ)-$(od -An -N2 -tx1 /dev/urandom | tr -d ' \n')}"
export RUN_ID RUN_STARTED RUN_RECORD_TOOL="run-proxmox-tests.sh"

{
    echo "=== Molecule Proxmox Test Configuration ==="
    echo "Date:     $(date)"
    echo "Services: $SERVICES"
    echo "Scenario: ${SCENARIO}"
    echo "Clone:    ${DISTRO}, slot ${SLOT}: ${SLOT_NODE} VMID ${SLOT_VMID} ${SLOT_IP}, ${SLOT_MEM} MiB, ${SLOT_CORES} cores, ${SLOT_DISK}"
    echo "Log:      $LOG_FILE"
    echo "==========================================="
    echo
} | tee "$LOG_FILE"

# Activate virtual environment if present
if [ -d "solti-venv" ]; then
    source solti-venv/bin/activate
elif [ -d "../solti-venv" ]; then
    source ../solti-venv/bin/activate
fi

TEMP_OUTPUT=$(mktemp)
{
    # Clear molecule state first: with no create/destroy in the sequence, a leftover
    # prepared=true (e.g. from a manual `molecule prepare`) makes `test` skip the
    # clean-slate prepare and converge then trips "already prepared".
    molecule reset -s "$SCENARIO" 2>&1
    molecule test -s "$SCENARIO" 2>&1
    echo $? > "$TEMP_OUTPUT"
} | tee -a "$LOG_FILE"

TEST_EXIT_CODE=$(cat "$TEMP_OUTPUT")
rm -f "$TEMP_OUTPUT"

{
    echo
    echo "=== Test Summary ==="
    echo "Completed: $(date)"
    if [ "$TEST_EXIT_CODE" -eq 0 ]; then
        echo "Status: SUCCESS"
    else
        echo "Status: FAILED (exit $TEST_EXIT_CODE)"
    fi
} | tee -a "$LOG_FILE"

ln -sf "$(basename "${LOG_FILE}")" "${OUTPUT_DIR}/latest_${TEST_NAME//-/_}_test.out"

if [ "$TEST_EXIT_CODE" -eq 0 ]; then
    echo "Tests completed successfully. Log: $LOG_FILE"
    exit 0
else
    echo "Tests failed. Log: $LOG_FILE"
    exit 1
fi
