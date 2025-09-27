# Self-Managed Kubernetes Cluster Setup with kubeadm

This guide explains how to configure a self-managed Kubernetes cluster using kubeadm on existing AWS infrastructure.

---

## Prerequisites

- Master and worker EC2 instances already provisioned
- SSH key pair available
- Security groups configured for Kubernetes ports:
  - 6443 (API server)
  - 2379-2380 (etcd)
  - 10250 (kubelet)
  - 10251-10252 (kube-scheduler, kube-controller-manager)
  - 30000-32767 (NodePort services)

---

## 1. SSH into Master Node

```bash
chmod 600 k8s-key.pem
ssh -i k8s-key.pem ubuntu@<MASTER_PUBLIC_IP>
```

---

## 2. Install Container Runtime + Kubernetes (ALL NODES)

**Run on ALL nodes (master + all workers):**

### System Updates and Prerequisites

```bash
# Update system
sudo apt-get update && sudo apt-get upgrade -y

# Install required packages
sudo apt-get install -y apt-transport-https ca-certificates curl gpg
```

### Configure Kernel Modules and Networking

```bash
# Load required kernel modules
cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF

sudo modprobe overlay
sudo modprobe br_netfilter

# Configure sysctl for Kubernetes networking
cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF

sudo sysctl --system
```

### Install and Configure Containerd

```bash
# Add Docker repository (for containerd)
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install containerd
sudo apt-get update && sudo apt-get install -y containerd.io

# Configure containerd with systemd cgroup driver
sudo containerd config default | sudo tee /etc/containerd/config.toml
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml

# Restart and enable containerd
sudo systemctl restart containerd
sudo systemctl enable containerd

# Verify containerd is running
sudo systemctl status containerd --no-pager
```

### Disable Swap

```bash
# Disable swap (required for kubelet)
sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab

# Verify swap is disabled
free -h
```

### Install Kubernetes Components

```bash
# Add Kubernetes repository
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.31/deb/Release.key | sudo gpg --dearmor -o /usr/share/keyrings/kubernetes-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/kubernetes-archive-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.31/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list

# Install specific version of Kubernetes components
sudo apt-get update
sudo apt-get install -y kubelet=1.31.* kubeadm=1.31.* kubectl=1.31.*
sudo apt-mark hold kubelet kubeadm kubectl

# Enable kubelet
sudo systemctl enable kubelet
```

### Verify Installation

```bash
# Check versions
kubeadm version
kubelet --version
kubectl version --client

# Verify containerd
sudo crictl version
```

---

## 3. Initialize Control Plane (MASTER ONLY)

**Run only on the master node:**

```bash
# Initialize the cluster
sudo kubeadm init \
  --pod-network-cidr=10.244.0.0/16 \
  --apiserver-advertise-address=<MASTER_PRIVATE_IP> \
  --control-plane-endpoint=<MASTER_PRIVATE_IP>

# Set up kubeconfig for current user
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config

# Verify master node is ready (may show NotReady until CNI is installed)
kubectl get nodes
kubectl get pods -n kube-system
```

**Important:** Save the `kubeadm join` command output - you'll need it for worker nodes!

---

## 4. Install Pod Network Add-on (MASTER ONLY)

**Run only on master:**

```bash
# Install Flannel CNI
kubectl apply -f https://raw.githubusercontent.com/flannel-io/flannel/master/Documentation/kube-flannel.yml

# Wait for Flannel pods to be ready
kubectl wait --for=condition=ready pod -l app=flannel -n kube-flannel --timeout=300s

# Verify master node is now Ready
kubectl get nodes
```

---

## 5. Join Worker Nodes

**On each worker node, run the join command from step 3:**

```bash
# Replace with your actual values from kubeadm init output
sudo kubeadm join <MASTER_PRIVATE_IP>:6443 \
  --token <TOKEN> \
  --discovery-token-ca-cert-hash sha256:<HASH>
```

**If you lost the join command, generate a new token on master:**

```bash
# On master node
kubeadm token create --print-join-command
```

---

## 6. Verify Cluster

**Run on master:**

```bash
# Check all nodes are Ready
kubectl get nodes -o wide

# Check system pods are running
kubectl get pods -n kube-system

# Check cluster info
kubectl cluster-info

# Verify worker nodes can schedule pods
kubectl get nodes -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[?(@.type==\"Ready\")].status,ROLES:.metadata.labels.node-role\\.kubernetes\\.io/control-plane
```

---

## 7. Test Deployment

```bash
# Create a test deployment
kubectl create deployment nginx-test --image=nginx:latest

# Scale the deployment
kubectl scale deployment nginx-test --replicas=3

# Expose the deployment
kubectl expose deployment nginx-test --type=NodePort --port=80

# Get service details
kubectl get svc nginx-test

# Check pod distribution across nodes
kubectl get pods -o wide

# Test access (use any worker node public IP with the NodePort)
curl http://<WORKER_PUBLIC_IP>:<NODEPORT>
```

---

## 8. Essential Cluster Configuration

### Configure kubectl autocompletion (optional)

```bash
# Add to ~/.bashrc
echo 'source <(kubectl completion bash)' >> ~/.bashrc
echo 'alias k=kubectl' >> ~/.bashrc
echo 'complete -F __start_kubectl k' >> ~/.bashrc
source ~/.bashrc
```

### Install metrics-server for resource monitoring

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# Wait for metrics-server to be ready
kubectl wait --for=condition=ready pod -l k8s-app=metrics-server -n kube-system --timeout=300s

# Test metrics (may take a few minutes to collect data)
kubectl top nodes
kubectl top pods -A
```

---

## 9. Troubleshooting

### Check cluster status

```bash
# Node status
kubectl describe nodes

# System pod logs
kubectl logs -n kube-system -l component=kube-apiserver
kubectl logs -n kube-system -l component=kube-controller-manager
kubectl logs -n kube-system -l component=kube-scheduler

# Flannel logs
kubectl logs -n kube-flannel-system -l app=flannel
```

### Common fixes

```bash
# Reset a node (if join fails)
sudo kubeadm reset
sudo rm -rf /etc/cni/net.d
sudo ipvsadm --clear  # if using ipvs

# Restart kubelet
sudo systemctl restart kubelet
sudo systemctl status kubelet

# Check containerd
sudo systemctl status containerd
sudo crictl ps
```

---

## 10. Cleanup

```bash
# Remove test deployment
kubectl delete deployment nginx-test
kubectl delete service nginx-test

# To completely reset a node
sudo kubeadm reset --cleanup-tmp-dir
sudo rm -rf /etc/cni/net.d
sudo rm -rf $HOME/.kube/config
```

---

## Security Notes

- Use private IPs for internal cluster communication
- Regularly update Kubernetes components
- Configure RBAC appropriately
- Consider using a load balancer for the API server in production
- Backup etcd regularly
- Monitor cluster security with tools like Falco or OPA Gatekeeper
