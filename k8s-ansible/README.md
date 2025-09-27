# **Self-Managed Kubernetes Cluster with Ansible**

## **Directory Structure**

```
k8s-ansible/
├── inventory.ini
├── group_vars.yml
├── master.yml
├── worker.yml
└── README.md
```

---

## **1️⃣ Inventory (`inventory.ini`)**

```ini
[masters]
master ansible_host=<MASTER_PUBLIC_IP> ansible_user=ubuntu

[workers]
worker1 ansible_host=<WORKER1_PUBLIC_IP> ansible_user=ubuntu
worker2 ansible_host=<WORKER2_PUBLIC_IP> ansible_user=ubuntu
```

- `[masters]` – Master node(s) IPs
- `[workers]` – Worker node(s) IPs
- Used by Ansible to know which node runs which playbook.

---

## **2️⃣ Variables (`group_vars.yml`)**

```yaml
ansible_ssh_private_key_file: ~/k8s-key.pem
k8s_version: "1.31.0-00"
pod_network_cidr: "10.244.0.0/16"
```

- `ansible_ssh_private_key_file` – SSH private key for node access
- `k8s_version` – Kubernetes version to install
- `pod_network_cidr` – Pod network for Flannel CNI

---

## **3️⃣ Master Playbook (`master.yml`)**

- Bootstraps Python on bare nodes
- Updates system, installs dependencies, disables swap
- Installs containerd and configures cgroup driver
- Installs Kubernetes components (`kubeadm`, `kubelet`, `kubectl`)
- Initializes Kubernetes master node
- Copies kubeconfig for user
- Generates `kubeadm join` command
- Installs Flannel CNI and metrics-server

**Key Sections in `master.yml`:**

```yaml
- hosts: masters
  gather_facts: no
  become: yes
  tasks:
    - name: Ensure Python3 is installed
      raw: |
        apt-get update && apt-get install -y python3 python3-apt
      changed_when: false

    - name: Gather facts (after Python)
      setup:

    - name: Update system and install dependencies
      apt:
        update_cache: yes
        upgrade: dist
        name:
          - apt-transport-https
          - ca-certificates
          - curl
          - gnupg
        state: present

    - name: Load kernel modules
      copy:
        dest: /etc/modules-load.d/k8s.conf
        content: |
          overlay
          br_netfilter

    - name: Apply sysctl settings
      copy:
        dest: /etc/sysctl.d/k8s.conf
        content: |
          net.bridge.bridge-nf-call-iptables  = 1
          net.bridge.bridge-nf-call-ip6tables = 1
          net.ipv4.ip_forward                 = 1

    - name: Reload sysctl
      command: sysctl --system

    - name: Disable swap
      command: swapoff -a
      ignore_errors: yes

    - name: Comment swap in fstab
      replace:
        path: /etc/fstab
        regexp: "^([^#].*swap.*)$"
        replace: '# \1'

    - name: Install containerd
      apt:
        name: containerd.io
        state: present

    - name: Configure containerd
      command: containerd config default
      register: containerd_config

    - name: Save containerd config
      copy:
        content: "{{ containerd_config.stdout | regex_replace('SystemdCgroup = false','SystemdCgroup = true') }}"
        dest: /etc/containerd/config.toml

    - name: Enable containerd
      systemd:
        name: containerd
        enabled: yes
        state: restarted

    - name: Install Kubernetes components
      apt:
        name:
          - kubelet={{ k8s_version }}
          - kubeadm={{ k8s_version }}
          - kubectl={{ k8s_version }}
        state: present

    - name: Initialize master node
      command: >
        kubeadm init
        --apiserver-advertise-address={{ ansible_host }}
        --pod-network-cidr={{ pod_network_cidr }}
      register: kubeadm_init
      args:
        creates: /etc/kubernetes/admin.conf

    - name: Copy kubeconfig for master
      copy:
        src: /etc/kubernetes/admin.conf
        dest: ~/.kube/config
        remote_src: yes
        owner: "{{ ansible_user }}"
        group: "{{ ansible_user }}"
        mode: 0644

    - name: Generate join command
      shell: kubeadm token create --print-join-command
      register: join_command
      changed_when: false

    - name: Install Flannel CNI
      command: kubectl apply -f https://raw.githubusercontent.com/flannel-io/flannel/master/Documentation/kube-flannel.yml

    - name: Install metrics-server
      command: kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

---

## **4️⃣ Worker Playbook (`worker.yml`)**

- Bootstraps Python on bare nodes
- Updates system, installs dependencies, disables swap
- Installs containerd and configures cgroup driver
- Installs Kubernetes components (`kubeadm`, `kubelet`)
- Joins worker nodes to the cluster using master’s join command

**Key Sections in `worker.yml`:**

```yaml
- hosts: workers
  gather_facts: no
  become: yes
  tasks:
    - name: Ensure Python3 is installed
      raw: |
        apt-get update && apt-get install -y python3 python3-apt
      changed_when: false

    - name: Gather facts (after Python)
      setup:

    - name: Update system and install dependencies
      apt:
        update_cache: yes
        upgrade: dist
        name:
          - apt-transport-https
          - ca-certificates
          - curl
          - gnupg
        state: present

    - name: Load kernel modules
      copy:
        dest: /etc/modules-load.d/k8s.conf
        content: |
          overlay
          br_netfilter

    - name: Apply sysctl settings
      copy:
        dest: /etc/sysctl.d/k8s.conf
        content: |
          net.bridge.bridge-nf-call-iptables  = 1
          net.bridge.bridge-nf-call-ip6tables = 1
          net.ipv4.ip_forward                 = 1

    - name: Reload sysctl
      command: sysctl --system

    - name: Disable swap
      command: swapoff -a
      ignore_errors: yes

    - name: Comment swap in fstab
      replace:
        path: /etc/fstab
        regexp: "^([^#].*swap.*)$"
        replace: '# \1'

    - name: Install containerd
      apt:
        name: containerd.io
        state: present

    - name: Configure containerd
      command: containerd config default
      register: containerd_config

    - name: Save containerd config
      copy:
        content: "{{ containerd_config.stdout | regex_replace('SystemdCgroup = false','SystemdCgroup = true') }}"
        dest: /etc/containerd/config.toml

    - name: Enable containerd
      systemd:
        name: containerd
        enabled: yes
        state: restarted

    - name: Install Kubernetes components
      apt:
        name:
          - kubelet={{ k8s_version }}
          - kubeadm={{ k8s_version }}
        state: present

    - name: Join worker to cluster
      command: "{{ hostvars[groups['masters'][0]].join_command.stdout }} --ignore-preflight-errors=all"
      args:
        creates: /etc/kubernetes/kubelet.conf
```

---

## **5️⃣ Key Ansible Modules Explained**

| Module            | Purpose                                                                                    |
| ----------------- | ------------------------------------------------------------------------------------------ |
| **raw**           | Runs shell commands directly over SSH, bypassing Python. Used to bootstrap Python3.        |
| **setup**         | Gathers host facts (OS, IPs, memory, etc.) after Python is available.                      |
| **apt**           | Installs or updates packages. Idempotent.                                                  |
| **copy**          | Copies content/files to remote host. Used for sysctl and kernel module configs.            |
| **replace**       | Replaces text in files. Used to comment out swap in `/etc/fstab`.                          |
| **command**       | Runs a command without shell features. Used for `sysctl`, `kubeadm init`, `kubectl apply`. |
| **shell**         | Runs a shell command with shell features. Used to generate `kubeadm join` command.         |
| **systemd**       | Enables and starts services (`containerd`).                                                |
| **register**      | Captures task output for later use (`join_command`).                                       |
| **args: creates** | Ensures a command runs only if a file does not exist. Prevents re-running join.            |
| **hostvars**      | Access variables from another host (master). Used to pass `join_command` to workers.       |

---

## **6️⃣ Features**

- Works on completely bare Ubuntu nodes
- Integrated Python bootstrap in playbooks
- Master generates `kubeadm join` automatically
- Worker playbook joins new nodes automatically
- Idempotent: safe to re-run on existing nodes
- Flannel CNI and metrics-server installed
- Scalable: add new workers in `inventory.ini` and re-run `worker.yml`

---

## **7️⃣ Usage**

```bash
# Run master playbook
ansible-playbook -i inventory.ini master.yml

# Run worker playbook
ansible-playbook -i inventory.ini worker.yml

# Add new worker nodes
# 1. Add to inventory.ini under [workers]
# 2. Re-run worker.yml
ansible-playbook -i inventory.ini worker.yml
```
