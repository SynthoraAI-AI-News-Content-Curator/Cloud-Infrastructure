#!/bin/bash
set -e

# Disaster Recovery Script
# Usage: ./disaster-recovery.sh [backup|restore] [component]

ACTION=${1:-backup}
COMPONENT=${2:-all}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_BUCKET="s3://synthoraai-backups/dr"

echo "====================================="
echo "Disaster Recovery: $ACTION"
echo "Component: $COMPONENT"
echo "Timestamp: $TIMESTAMP"
echo "====================================="

backup_etcd() {
    echo "Backing up etcd..."

    for cluster in synthoraai-primary synthoraai-west synthoraai-eu; do
        echo "Backing up etcd for cluster: $cluster"

        ETCDCTL_API=3 etcdctl snapshot save \
            "/tmp/etcd-backup-${cluster}-${TIMESTAMP}.db" \
            --endpoints=https://127.0.0.1:2379 \
            --cacert=/etc/kubernetes/pki/etcd/ca.crt \
            --cert=/etc/kubernetes/pki/etcd/server.crt \
            --key=/etc/kubernetes/pki/etcd/server.key

        aws s3 cp "/tmp/etcd-backup-${cluster}-${TIMESTAMP}.db" \
            "${BACKUP_BUCKET}/etcd/${cluster}/"

        echo "Etcd backup for $cluster completed"
    done
}

restore_etcd() {
    echo "Restoring etcd..."

    CLUSTER=${3:-synthoraai-primary}
    BACKUP_FILE=${4}

    if [ -z "$BACKUP_FILE" ]; then
        echo "Error: Backup file not specified"
        exit 1
    fi

    # Download backup
    aws s3 cp "${BACKUP_BUCKET}/etcd/${CLUSTER}/${BACKUP_FILE}" /tmp/

    # Stop etcd
    systemctl stop etcd

    # Restore snapshot
    ETCDCTL_API=3 etcdctl snapshot restore "/tmp/${BACKUP_FILE}" \
        --name ${CLUSTER} \
        --initial-cluster ${CLUSTER}=https://127.0.0.1:2380 \
        --initial-cluster-token etcd-cluster-1 \
        --initial-advertise-peer-urls https://127.0.0.1:2380 \
        --data-dir /var/lib/etcd

    # Start etcd
    systemctl start etcd

    echo "Etcd restored successfully"
}

backup_vault() {
    echo "Backing up Vault..."

    export VAULT_ADDR="https://vault.synthoraai.com:8200"

    # Create snapshot
    vault operator raft snapshot save "/tmp/vault-backup-${TIMESTAMP}.snap"

    # Upload to S3
    aws s3 cp "/tmp/vault-backup-${TIMESTAMP}.snap" \
        "${BACKUP_BUCKET}/vault/"

    # Backup Vault configuration
    kubectl get secret -n vault vault-tls -o yaml > "/tmp/vault-tls-${TIMESTAMP}.yaml"
    kubectl get configmap -n vault vault-config -o yaml > "/tmp/vault-config-${TIMESTAMP}.yaml"

    aws s3 cp "/tmp/vault-tls-${TIMESTAMP}.yaml" "${BACKUP_BUCKET}/vault/config/"
    aws s3 cp "/tmp/vault-config-${TIMESTAMP}.yaml" "${BACKUP_BUCKET}/vault/config/"

    echo "Vault backup completed"
}

restore_vault() {
    echo "Restoring Vault..."

    BACKUP_FILE=${3}

    if [ -z "$BACKUP_FILE" ]; then
        echo "Error: Backup file not specified"
        exit 1
    fi

    # Download backup
    aws s3 cp "${BACKUP_BUCKET}/vault/${BACKUP_FILE}" /tmp/

    # Restore snapshot
    export VAULT_ADDR="https://vault.synthoraai.com:8200"
    vault operator raft snapshot restore "/tmp/${BACKUP_FILE}"

    echo "Vault restored successfully"
}

backup_databases() {
    echo "Backing up databases..."

    # PostgreSQL
    for db in $(kubectl get pods -n database -l app=postgresql -o jsonpath='{.items[*].metadata.name}'); do
        echo "Backing up PostgreSQL: $db"

        kubectl exec -n database $db -- \
            pg_dumpall -U postgres | gzip > "/tmp/postgres-${db}-${TIMESTAMP}.sql.gz"

        aws s3 cp "/tmp/postgres-${db}-${TIMESTAMP}.sql.gz" \
            "${BACKUP_BUCKET}/databases/postgresql/"
    done

    # MongoDB
    for db in $(kubectl get pods -n database -l app=mongodb -o jsonpath='{.items[*].metadata.name}'); do
        echo "Backing up MongoDB: $db"

        kubectl exec -n database $db -- \
            mongodump --archive | gzip > "/tmp/mongodb-${db}-${TIMESTAMP}.archive.gz"

        aws s3 cp "/tmp/mongodb-${db}-${TIMESTAMP}.archive.gz" \
            "${BACKUP_BUCKET}/databases/mongodb/"
    done

    # Redis
    for db in $(kubectl get pods -n redis -l app=redis -o jsonpath='{.items[*].metadata.name}'); do
        echo "Backing up Redis: $db"

        kubectl exec -n redis $db -- redis-cli SAVE
        kubectl cp "redis/$db:/data/dump.rdb" "/tmp/redis-${db}-${TIMESTAMP}.rdb"

        aws s3 cp "/tmp/redis-${db}-${TIMESTAMP}.rdb" \
            "${BACKUP_BUCKET}/databases/redis/"
    done

    echo "Database backups completed"
}

restore_databases() {
    echo "Restoring databases..."

    DB_TYPE=${3:-all}
    BACKUP_FILE=${4}

    if [ "$DB_TYPE" == "postgresql" ]; then
        aws s3 cp "${BACKUP_BUCKET}/databases/postgresql/${BACKUP_FILE}" /tmp/
        gunzip -c "/tmp/${BACKUP_FILE}" | kubectl exec -i -n database postgresql-0 -- psql -U postgres
    elif [ "$DB_TYPE" == "mongodb" ]; then
        aws s3 cp "${BACKUP_BUCKET}/databases/mongodb/${BACKUP_FILE}" /tmp/
        gunzip -c "/tmp/${BACKUP_FILE}" | kubectl exec -i -n database mongodb-0 -- mongorestore --archive
    elif [ "$DB_TYPE" == "redis" ]; then
        aws s3 cp "${BACKUP_BUCKET}/databases/redis/${BACKUP_FILE}" /tmp/redis-restore.rdb
        kubectl cp "/tmp/redis-restore.rdb" "redis/redis-0:/data/dump.rdb"
        kubectl exec -n redis redis-0 -- redis-cli SHUTDOWN SAVE
        kubectl delete pod -n redis redis-0
    fi

    echo "Database restore completed"
}

backup_persistent_volumes() {
    echo "Backing up persistent volumes..."

    # Get all PVCs
    kubectl get pvc --all-namespaces -o json | \
        jq -r '.items[] | "\(.metadata.namespace)/\(.metadata.name)"' | \
        while read pvc; do
            namespace=$(echo $pvc | cut -d'/' -f1)
            name=$(echo $pvc | cut -d'/' -f2)

            echo "Creating snapshot for PVC: $namespace/$name"

            # Create VolumeSnapshot
            cat <<EOF | kubectl apply -f -
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshot
metadata:
  name: ${name}-snapshot-${TIMESTAMP}
  namespace: ${namespace}
spec:
  volumeSnapshotClassName: csi-aws-vsc
  source:
    persistentVolumeClaimName: ${name}
EOF
        done

    echo "PV backups completed"
}

backup_configs() {
    echo "Backing up Kubernetes configurations..."

    mkdir -p "/tmp/k8s-backup-${TIMESTAMP}"

    # Backup all resources
    for ns in $(kubectl get ns -o jsonpath='{.items[*].metadata.name}'); do
        mkdir -p "/tmp/k8s-backup-${TIMESTAMP}/${ns}"

        kubectl get all,ingress,configmap,secret,pvc,serviceaccount,role,rolebinding \
            -n $ns -o yaml > "/tmp/k8s-backup-${TIMESTAMP}/${ns}/all.yaml" 2>/dev/null || true
    done

    # Create tarball
    tar -czf "/tmp/k8s-backup-${TIMESTAMP}.tar.gz" -C /tmp "k8s-backup-${TIMESTAMP}"

    # Upload to S3
    aws s3 cp "/tmp/k8s-backup-${TIMESTAMP}.tar.gz" \
        "${BACKUP_BUCKET}/kubernetes/"

    # Cleanup
    rm -rf "/tmp/k8s-backup-${TIMESTAMP}" "/tmp/k8s-backup-${TIMESTAMP}.tar.gz"

    echo "Kubernetes configuration backup completed"
}

restore_configs() {
    echo "Restoring Kubernetes configurations..."

    BACKUP_FILE=${3}

    if [ -z "$BACKUP_FILE" ]; then
        echo "Error: Backup file not specified"
        exit 1
    fi

    # Download backup
    aws s3 cp "${BACKUP_BUCKET}/kubernetes/${BACKUP_FILE}" /tmp/

    # Extract
    tar -xzf "/tmp/${BACKUP_FILE}" -C /tmp

    # Restore
    BACKUP_DIR=$(basename "$BACKUP_FILE" .tar.gz)

    for ns_dir in /tmp/${BACKUP_DIR}/*; do
        ns=$(basename "$ns_dir")

        echo "Restoring namespace: $ns"
        kubectl apply -f "${ns_dir}/all.yaml" || true
    done

    # Cleanup
    rm -rf "/tmp/${BACKUP_DIR}" "/tmp/${BACKUP_FILE}"

    echo "Kubernetes configuration restore completed"
}

# Main execution
case $ACTION in
    backup)
        case $COMPONENT in
            all)
                backup_etcd
                backup_vault
                backup_databases
                backup_persistent_volumes
                backup_configs
                ;;
            etcd)
                backup_etcd
                ;;
            vault)
                backup_vault
                ;;
            databases)
                backup_databases
                ;;
            pv)
                backup_persistent_volumes
                ;;
            configs)
                backup_configs
                ;;
            *)
                echo "Unknown component: $COMPONENT"
                exit 1
                ;;
        esac
        ;;

    restore)
        case $COMPONENT in
            etcd)
                restore_etcd "$@"
                ;;
            vault)
                restore_vault "$@"
                ;;
            databases)
                restore_databases "$@"
                ;;
            configs)
                restore_configs "$@"
                ;;
            *)
                echo "Unknown component: $COMPONENT"
                exit 1
                ;;
        esac
        ;;

    *)
        echo "Unknown action: $ACTION"
        echo "Usage: $0 [backup|restore] [component]"
        exit 1
        ;;
esac

echo "Disaster recovery operation completed successfully"
