# Self-Managed HA Kubernetes Cluster Setup with terraform ansible kubeadm

This guide explains how to configure a self-managed Kubernetes cluster using kubeadm on existing AWS infrastructure.

---

## Prerequisites

- aws cli configured
- terraform installed
- ansible installed

## This terraform does not create the NLB using terraform so please make sure you create that manually and update the ansible playbook. Rest of the ifra is created by these terraform code.

---

## 1. cd into terraform-infra folder

```bash
cd ./terraform-infra

```

```bash

terraform init

```

then

```bash

terraform plan

```

then

```bash

terraform apply

```

After this you will see the ip address of master and worker nodes in the output. copy these addresses and update the `inventory.ini` file in the k8s-ansible folder.

---

## 2. cd into k8s-ansible folder

```bash
cd ../k8s-ansible

```

## 3. update the `inventory.ini ` file

make sure you update the `inventory.ini` file and it has the correct ip addresses of nodes and thier login credentails

## 4. Prepare nodes

Apply the below command to install all the dependenices on all nodes.

```bash

ansible-playbook -i inventory.ini all.yaml

```

## 5. Initailize the cluster

make sure the `control_plane_endpoint` variable in `init-cluster.yml` file points to the nlb dns and nlb dns has tcp port 6443 open.

```bash

ansible-playbook -i inventory.ini init-cluster.yml

```

## 6. Join worker nodes

```bash

ansible-playbook -i inventory.ini worker.yml

```

## 7. Join additional master nodes

```bash

ansible-playbook -i inventory.ini join-master.yaml

```
