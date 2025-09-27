variable "region" {
  default = "us-east-1"
}

variable "ami_id" {
  # Ubuntu 22.04 LTS (update with latest for your AWS region)
  default = "ami-0360c520857e3138f"
}

variable "instance_type" {
  default = "t3.medium"
}

variable "my_ip" {
  description = "Your public IP with /32 (for SSH)"
  default     = "0.0.0.0/0" # replace with your real IP for security
}

variable "master_count" {
  default = 2
}
variable "worker_count" {
  default = 2
}
