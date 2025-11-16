# Cloud Infrastructure Architecture

## Overview

This document describes the comprehensive multi-cloud architecture supporting all 19 SynthoraAI microservices across AWS, GCP, and Azure.

## Architecture Diagram (ASCII)

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              Global Load Balancer                            │
│                         (Route53 / Cloud DNS / Traffic Manager)              │
└────────────┬─────────────────────┬────────────────────┬──────────────────────┘
             │                     │                    │
    ┌────────▼────────┐   ┌────────▼────────┐  ┌──────▼──────────┐
    │   AWS Region    │   │   GCP Region    │  │  Azure Region   │
    │   us-east-1     │   │  us-central1    │  │    eastus       │
    └────────┬────────┘   └────────┬────────┘  └──────┬──────────┘
             │                     │                    │
    ┌────────▼──────────────────────▼────────────────────▼──────────┐
    │                  VPN Mesh Network                              │
    │          (IPSec Tunnels between all regions)                   │
    └────────┬──────────────────────┬────────────────────┬──────────┘
             │                      │                    │
    ┌────────▼────────┐    ┌────────▼────────┐  ┌──────▼──────────┐
    │   EKS Cluster   │    │   GKE Cluster   │  │  AKS Cluster    │
    │   (3 AZs)       │    │   (3 Zones)     │  │  (3 Zones)      │
    └────────┬────────┘    └────────┬────────┘  └──────┬──────────┘
             │                      │                    │
    ┌────────▼──────────────────────▼────────────────────▼──────────┐
    │                      Istio Service Mesh                        │
    │              (mTLS, Traffic Management, Observability)         │
    └────────┬──────────────────────┬────────────────────┬──────────┘
             │                      │                    │
    ┌────────▼─────────┐   ┌────────▼─────────┐ ┌──────▼─────────┐
    │  HashiCorp Vault │   │ HashiCorp Consul │ │  Service Mesh  │
    │  (Secrets Mgmt)  │   │ (Service Disc.)  │ │  (Istio/Envoy) │
    └──────────────────┘   └──────────────────┘ └────────────────┘
```

## Multi-Cloud Strategy

### Cloud Provider Responsibilities

| Provider | Primary Use Case | Services |
|----------|-----------------|----------|
| **AWS** | Primary production workloads | EKS, RDS, ElastiCache, S3, Lambda |
| **GCP** | AI/ML workloads, Analytics | GKE, Cloud SQL, BigQuery, Vertex AI |
| **Azure** | Disaster recovery, Geographic expansion | AKS, Azure Database, Blob Storage |

### Regional Distribution

#### AWS Regions
- **us-east-1** (Primary)
  - Main production workloads
  - API Gateway
  - Data processing services

- **us-west-2** (Secondary)
  - ML model training
  - GPU-intensive workloads

- **eu-west-1** (Tertiary)
  - European data residency
  - GDPR compliance

#### GCP Regions
- **us-central1** (Primary)
  - AI/ML training pipelines
  - BigQuery analytics

- **europe-west1** (Secondary)
  - European AI workloads

#### Azure Regions
- **eastus** (Primary)
  - Disaster recovery site

- **westeurope** (Secondary)
  - European DR site

## Service Distribution

### 1. API & Gateway Layer

```
┌─────────────────────────────────────────────────┐
│              API Gateway Service                 │
│  - Kong/Ambassador API Gateway                  │
│  - Rate limiting: 1000 req/min                  │
│  - Authentication: JWT + OAuth2                 │
│  - Load Balancing: Round-robin + Least-conn    │
│  - Replicas: 5-50 (auto-scaling)               │
└─────────────────────────────────────────────────┘
                        │
        ┌───────────────┼───────────────┐
        ▼               ▼               ▼
    Services        Services        Services
```

**Deployment:**
- AWS EKS (us-east-1): 5 replicas (primary)
- AWS EKS (us-west-2): 3 replicas (secondary)
- GCP GKE: 2 replicas (backup)

### 2. AI/ML Services

#### LLM Finetuning Lab
```
┌────────────────────────────────────────┐
│      LLM Finetuning Lab                │
│  - GPU Nodes: g4dn.xlarge (AWS)       │
│  - TPU Nodes: v3-8 (GCP)              │
│  - Model Storage: S3 + GCS            │
│  - Training Framework: PyTorch/TF     │
│  - Auto-scaling: Based on queue depth │
└────────────────────────────────────────┘
```

**Resources:**
- GPU: 1-5 NVIDIA T4/V100
- Memory: 16-32 GB per pod
- Storage: 500 GB EFS (models), 1 TB EFS (datasets)

#### ML Models Service
```
┌────────────────────────────────────────┐
│         ML Models Service              │
│  - Model Serving: TFServing/TorchServe│
│  - Model Registry: MLflow             │
│  - Versioning: DVC                    │
│  - A/B Testing: Istio traffic split  │
└────────────────────────────────────────┘
```

**Deployment:**
- AWS: Primary model serving
- GCP: Model training and experimentation
- Model versions: Blue/green deployment

### 3. Data Processing

#### Realtime Stream Processor
```
┌────────────────────────────────────────┐
│    Realtime Stream Processor           │
│  - Kafka Cluster: 5 brokers           │
│  - Flink: 10 task managers            │
│  - Processing: 100k events/sec        │
│  - Latency: <100ms p99                │
└────────────────────────────────────────┘
```

**Architecture:**
```
Events → Kafka → Flink → Redis Cache → Services
                   │
                   ├→ PostgreSQL (Aggregates)
                   ├→ S3 (Raw Events)
                   └→ Elasticsearch (Search)
```

#### Data Governance Toolkit
```
┌────────────────────────────────────────┐
│     Data Governance Toolkit            │
│  - Data Catalog: Apache Atlas         │
│  - Lineage Tracking: Amundsen         │
│  - Quality Checks: Great Expectations │
│  - Compliance: GDPR/CCPA automated    │
└────────────────────────────────────────┘
```

### 4. Knowledge & Content

#### Knowledge Graph Builder
```
┌────────────────────────────────────────┐
│     Knowledge Graph Builder            │
│  - Graph DB: Neo4j Enterprise         │
│  - Cluster: 3 core + 2 read replicas  │
│  - Algorithms: PageRank, Community    │
│  - Storage: 100 GB per node           │
└────────────────────────────────────────┘
```

**Graph Schema:**
```
(Entity)-[RELATES_TO]->(Entity)
(Content)-[TAGGED_WITH]->(Tag)
(User)-[INTERESTED_IN]->(Topic)
```

### 5. Content Pipeline

#### Content Pipeline Orchestrator
```
┌────────────────────────────────────────┐
│   Content Pipeline Orchestrator        │
│  - Workflow Engine: Apache Airflow     │
│  - DAGs: 50+ content workflows        │
│  - Scheduling: Cron + Event-based     │
│  - Monitoring: Airflow + Prometheus   │
└────────────────────────────────────────┘
```

**Pipeline Flow:**
```
Crawler → OCR → NLP Processing → Knowledge Graph → Publisher
                                       │
                                       ├→ Quality Check
                                       └→ Metrics Dashboard
```

## Data Layer Architecture

### Databases

#### PostgreSQL (Primary Datastore)
```
┌─────────────────────────────────────────────────┐
│              PostgreSQL Cluster                  │
│  Master (us-east-1)                             │
│    ├─ Read Replica 1 (us-east-1a)              │
│    ├─ Read Replica 2 (us-east-1b)              │
│    └─ Read Replica 3 (us-west-2)               │
│  Failover: < 30 seconds                         │
│  Backup: Every 6 hours, 30 days retention      │
└─────────────────────────────────────────────────┘
```

**Configuration:**
- Instance: db.r6g.xlarge
- Storage: 100 GB - 1 TB (auto-scaling)
- Connections: Up to 1000
- Extensions: pg_stat_statements, timescaledb

#### Redis (Caching & Sessions)
```
┌─────────────────────────────────────────────────┐
│              Redis Cluster                       │
│  Primary Cluster (us-east-1)                    │
│    ├─ Node 1 (Master)                           │
│    ├─ Node 2 (Replica)                          │
│    └─ Node 3 (Replica)                          │
│  Cache Hit Rate: >95%                           │
│  Eviction Policy: allkeys-lru                   │
└─────────────────────────────────────────────────┘
```

**Use Cases:**
- Session storage
- API response caching
- Real-time leaderboards
- Rate limiting counters

#### Neo4j (Graph Database)
```
┌─────────────────────────────────────────────────┐
│              Neo4j Cluster                       │
│  Core Servers: 3                                │
│  Read Replicas: 2                               │
│  Causal Clustering: Enabled                     │
│  Backup: Daily, 30 days retention               │
└─────────────────────────────────────────────────┘
```

### Storage

#### Object Storage Distribution

| Purpose | AWS S3 | GCP GCS | Azure Blob |
|---------|--------|---------|------------|
| ML Models | Primary | Replica | DR |
| Training Data | Primary | Replica | DR |
| Content Assets | Primary + CloudFront | Replica | DR |
| Backups | Primary | Replica | DR |
| Logs | Primary | - | - |

**Lifecycle Policies:**
```
0-30 days:    Standard
30-90 days:   Standard-IA
90-180 days:  Glacier
180+ days:    Deep Archive
```

## Networking Architecture

### VPC Design

#### AWS VPC (us-east-1)
```
10.0.0.0/16 (VPC)
├── 10.0.1.0/24  (Private Subnet AZ-a) - EKS Nodes
├── 10.0.2.0/24  (Private Subnet AZ-b) - EKS Nodes
├── 10.0.3.0/24  (Private Subnet AZ-c) - EKS Nodes
├── 10.0.101.0/24 (Public Subnet AZ-a) - Load Balancers
├── 10.0.102.0/24 (Public Subnet AZ-b) - Load Balancers
└── 10.0.103.0/24 (Public Subnet AZ-c) - Load Balancers
```

### VPN Mesh

```
     AWS (us-east-1)
         ╱ │ ╲
        ╱  │  ╲
       ╱   │   ╲
  GCP     Azure  AWS (us-west-2)
   │       │         │
   └───────┴─────────┘

All sites fully meshed via IPSec
Bandwidth: 1 Gbps per tunnel
Latency: <50ms between regions
```

### Service Mesh (Istio)

```
┌────────────────────────────────────────┐
│          Istio Control Plane           │
│  - istiod (Pilot, Citadel, Galley)   │
│  - Multi-cluster setup                │
│  - mTLS: STRICT mode                  │
└────────────────────────────────────────┘
              │
    ┌─────────┼─────────┐
    ▼         ▼         ▼
  Envoy     Envoy     Envoy
  Proxy     Proxy     Proxy
    │         │         │
    ▼         ▼         ▼
 Service   Service   Service
```

**Features:**
- Automatic mTLS between services
- Traffic splitting for canary deployments
- Circuit breaking
- Retry and timeout policies
- Distributed tracing with Jaeger

## Security Architecture

### Zero Trust Security Model

```
┌─────────────────────────────────────────────────┐
│              Security Layers                     │
│                                                  │
│  1. Network Layer                               │
│     - VPC Isolation                             │
│     - Security Groups / Firewall Rules          │
│     - Network Policies                          │
│                                                  │
│  2. Identity Layer                              │
│     - IAM Roles (Cloud providers)               │
│     - RBAC (Kubernetes)                         │
│     - Workload Identity                         │
│                                                  │
│  3. Application Layer                           │
│     - mTLS (Istio)                              │
│     - JWT Authentication                        │
│     - OAuth2 / OIDC                             │
│                                                  │
│  4. Data Layer                                  │
│     - Encryption at Rest (KMS)                  │
│     - Encryption in Transit (TLS 1.3)           │
│     - Database Encryption                       │
│                                                  │
│  5. Secrets Management                          │
│     - HashiCorp Vault                           │
│     - Dynamic Secrets                           │
│     - Automatic Rotation                        │
└─────────────────────────────────────────────────┘
```

### Secrets Management (Vault)

```
┌────────────────────────────────────────┐
│         HashiCorp Vault                │
│  Cluster: 5 nodes (HA)                │
│  Auto-unseal: AWS KMS                 │
│  Storage Backend: Consul              │
│  Replication: Multi-region            │
└────────────────────────────────────────┘
         │
         ├→ Database Credentials (Dynamic)
         ├→ API Keys (Encrypted)
         ├→ TLS Certificates (PKI)
         ├→ Cloud Credentials (AWS/GCP/Azure)
         └→ Application Secrets
```

**Secret Engines:**
- KV v2: Static secrets
- Database: Dynamic PostgreSQL/MongoDB credentials
- PKI: Certificate generation
- AWS/GCP/Azure: Dynamic cloud credentials
- Transit: Encryption as a service

## Monitoring & Observability

### Metrics (Prometheus + Grafana)

```
┌────────────────────────────────────────┐
│        Prometheus Federation           │
│  Region: us-east-1 (Primary)          │
│    ├─ Scrapes: All EKS clusters       │
│    ├─ Remote Write: Thanos            │
│    └─ Retention: 30 days local        │
│                                        │
│  Thanos (Long-term storage)           │
│    ├─ Storage: S3                     │
│    ├─ Retention: 2 years              │
│    └─ Downsampling: Enabled           │
└────────────────────────────────────────┘
```

**Dashboards:**
- Cluster Overview
- Service Performance
- Database Metrics
- Cost Analysis
- SLA Compliance

### Logging (ELK Stack + Loki)

```
Application Logs → Promtail/Fluentd → Loki → Grafana
                                         │
                                         └→ S3 (Archive)

Audit Logs → Filebeat → Elasticsearch → Kibana
                          │
                          └→ S3 (Archive)
```

### Distributed Tracing (Jaeger)

```
Service A → Service B → Service C
    │           │           │
    └───────────┴───────────┴→ Jaeger Collector
                                    │
                              Elasticsearch
                                    │
                                Jaeger UI
```

**Trace Sampling:**
- Production: 10% sampling
- Staging: 100% sampling
- Error traces: Always sampled

## Disaster Recovery

### RTO & RPO

| Component | RTO | RPO | Backup Frequency |
|-----------|-----|-----|------------------|
| Kubernetes | 15 min | 5 min | Continuous |
| PostgreSQL | 30 min | 5 min | Every 6 hours |
| Redis | 5 min | 1 min | Real-time replication |
| Object Storage | Immediate | 0 | Cross-region replication |
| Vault | 10 min | 1 hour | Hourly snapshots |

### Failover Procedures

#### Database Failover
```
1. Health check detects master failure
2. Promote read replica to master (automated)
3. Update DNS records
4. Applications reconnect
Total time: <30 seconds
```

#### Region Failover
```
1. Monitor detects region outage
2. Route53 health check fails
3. Traffic redirected to secondary region
4. Auto-scaling increases capacity
Total time: <5 minutes
```

## Cost Optimization

### Resource Allocation

```
┌─────────────────────────────────────────────────┐
│        Compute Cost Distribution                 │
│                                                  │
│  Reserved Instances: 40% (baseline capacity)    │
│  On-Demand: 30% (predictable workloads)         │
│  Spot Instances: 30% (batch/ML training)        │
│                                                  │
│  Estimated Monthly Cost: $50,000-$75,000        │
│    - Compute: $30,000                           │
│    - Storage: $10,000                           │
│    - Networking: $8,000                         │
│    - Databases: $15,000                         │
│    - Other: $7,000                              │
└─────────────────────────────────────────────────┘
```

### Auto-Scaling Policies

```
Time-based scaling:
- Peak hours (9 AM - 6 PM): 100% capacity
- Off-peak: 50% capacity
- Weekends: 30% capacity

Metric-based scaling:
- CPU > 70%: Scale up
- Memory > 80%: Scale up
- Request queue > 100: Scale up
- CPU < 30% for 15 min: Scale down
```

## Compliance & Governance

### Data Residency

| Region | Data Types | Compliance |
|--------|-----------|-----------|
| US | All data | SOC2, HIPAA |
| EU | EU citizen data | GDPR |
| Asia | APAC user data | Local regulations |

### Audit Trail

```
All actions logged:
├─ API calls → CloudTrail/Cloud Audit
├─ Database changes → pg_audit
├─ Secret access → Vault audit logs
├─ K8s changes → Audit logs
└─ User access → Authentication logs

Retention: 7 years (compliance requirement)
```

## Performance Metrics

### SLAs

| Service | Availability | Latency (p95) | Latency (p99) |
|---------|-------------|---------------|---------------|
| API Gateway | 99.95% | <100ms | <200ms |
| LLM Services | 99.9% | <500ms | <1s |
| Stream Processor | 99.99% | <50ms | <100ms |
| Content Publisher | 99.95% | <200ms | <400ms |

### Capacity Planning

```
Current: 100k requests/minute
Peak: 500k requests/minute
Design capacity: 1M requests/minute
Growth projection: 20% per quarter
```

## Future Enhancements

1. **Edge Computing**: Deploy services to edge locations using AWS Wavelength/GCP Edge
2. **Serverless Migration**: Move batch jobs to Lambda/Cloud Functions
3. **ML Inference Optimization**: Implement model quantization and TensorRT
4. **Multi-region Active-Active**: Full active-active setup across all regions
5. **Cost Optimization**: Implement Spot instance bidding strategies
6. **Security**: Implement Service Mesh Authorization Policy (OPA)

---

For deployment instructions, see [DEPLOYMENT.md](DEPLOYMENT.md)

For operational runbooks, see [OPERATIONS.md](OPERATIONS.md)
