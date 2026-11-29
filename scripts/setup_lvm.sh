#!/usr/bin/env bash
set -euo pipefail

#config

TARGET_DEVICE="${TARGET_DEVICE:-/dev/disk/by-id/google-rag-data}"

VG_NAME="vg_rag"

LV_DB_NAME="lv_db"
LV_MODELS_NAME="lv_models"
SNAP_NAME="lv_db_snapshot"

MOUNT_DB="/data/db"
MOUNT_MODELS="/models"

echo "=========================================="
echo " LVM STORAGE CONFIGURATION"
echo "=========================================="


# 1: Wait for persistent disk


echo "=== [1/6] Waiting for Block Device ==="

TIMEOUT=60

while [ ! -b "$TARGET_DEVICE" ]; do
    if [ "$TIMEOUT" -le 0 ]; then
        echo "ERROR: Device $TARGET_DEVICE not found." >&2
        exit 1
    fi

    echo "Waiting for $TARGET_DEVICE..."
    sleep 2
    TIMEOUT=$((TIMEOUT - 2))
done

echo "Disk detected: $TARGET_DEVICE"

# STEP 2: Install/verify VM

echo "=== [2/6] Checking LVM Utilities ==="

if ! command -v pvcreate >/dev/null 2>&1; then
    apt-get update
    apt-get install -y lvm2
fi


# STEP 3: Create physical volume & Volume group


echo "=== [3/6] Configuring Volume Group ==="

if ! vgs "$VG_NAME" >/dev/null 2>&1; then
    vgcreate "$VG_NAME" "$TARGET_DEVICE"
else
    echo "Volume group $VG_NAME already exists."

    EXISTING_VG=$(pvs --noheadings -o vg_name "$TARGET_DEVICE" | xargs)

    if [ "$EXISTING_VG" != "$VG_NAME" ]; then
        echo "ERROR: $TARGET_DEVICE does not belong to $VG_NAME."
        exit 1
    fi
fi

# create logical volumes

echo "=== [4/6] Creating Logical Volumes ==="

if ! lvs "$VG_NAME/$LV_DB_NAME" >/dev/null 2>&1; then
    lvcreate -L 15G -n "$LV_DB_NAME" "$VG_NAME"
    mkfs.ext4 "/dev/$VG_NAME/$LV_DB_NAME"
fi

if ! lvs "$VG_NAME/$LV_MODELS_NAME" >/dev/null 2>&1; then
    lvcreate -L 25G -n "$LV_MODELS_NAME" "$VG_NAME"
    mkfs.ext4 "/dev/$VG_NAME/$LV_MODELS_NAME"
fi

# configure persistent mounts

echo "=== [5/6] Configuring Persistent Mounts ==="

mkdir -p "$MOUNT_DB" "$MOUNT_MODELS"

DB_UUID=$(blkid -s UUID -o value "/dev/$VG_NAME/$LV_DB_NAME")
MODELS_UUID=$(blkid -s UUID -o value "/dev/$VG_NAME/$LV_MODELS_NAME")

grep -q "$DB_UUID" /etc/fstab || \
    echo "UUID=$DB_UUID $MOUNT_DB ext4 defaults,nofail 0 2" >> /etc/fstab

grep -q "$MODELS_UUID" /etc/fstab || \
    echo "UUID=$MODELS_UUID $MOUNT_MODELS ext4 defaults,nofail 0 2" >> /etc/fstab

mount -a

# create snapshot

echo "=== [6/6] Creating LVM Snapshot ==="

if ! lvs "$VG_NAME/$SNAP_NAME" >/dev/null 2>&1; then
    lvcreate \
        --size 2G \
        --snapshot \
        --name "$SNAP_NAME" \
        "/dev/$VG_NAME/$LV_DB_NAME"
else
    echo "Snapshot $SNAP_NAME already exists."
fi

# FINAL VERIFICATION


echo "=========================================="
echo " LVM CONFIGURATION COMPLETE"
echo "=========================================="

echo "--- Logical Volumes ---"
lvs

echo "--- Volume Groups ---"
vgs

echo "--- Mounted Filesystems ---"
df -h "$MOUNT_DB" "$MOUNT_MODELS"

echo "Storage configuration completed successfully."
