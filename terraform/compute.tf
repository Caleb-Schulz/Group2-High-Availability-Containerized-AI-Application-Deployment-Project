# 3 VM ARCHITECTURE

locals {
  nodes = {
    web-01 = {
      machine_type = "e2-medium"
      subnet       = google_compute_subnetwork.web_subnet.id
      tags         = ["web-server"]
      boot_size    = 20
    }

    ai-01 = {
      machine_type = "e2-standard-4"
      subnet       = google_compute_subnetwork.ai_subnet.id
      tags         = ["ai-server"]
      boot_size    = 30
    }

    db-01 = {
      machine_type = "e2-medium"
      subnet       = google_compute_subnetwork.db_subnet.id
      tags         = ["db-server"]
      boot_size    = 20
    }
  }
}

# persistant data disk for DB-01

resource "google_compute_disk" "db_data" {
  name    = "rag-data"
  type    = "pd-balanced"
  zone    = var.zone
  project = var.project_id
  size    = 50

  labels = {
    project     = "group2-ai-app"
    environment = var.environment
    role        = "database-storage"
  }

  depends_on = [
    google_project_service.apis
  ]
}

# 3 compute instances

resource "google_compute_instance" "nodes" {
  for_each = local.nodes

  name         = "group2-${each.key}"
  machine_type = each.value.machine_type
  zone         = var.zone
  project      = var.project_id

  tags = each.value.tags

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = each.value.boot_size
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = each.value.subnet
  }

  
  metadata = {
   enable-oslogin = "TRUE"
   node-role      = each.key
   startup-script = file("${path.module}/../scripts/startup.sh")
  }


  scheduling {
    automatic_restart   = true
    on_host_maintenance = "MIGRATE"
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  labels = {
    project     = "group2-ai-app"
    environment = var.environment
    role        = each.key
  }

  allow_stopping_for_update = true

  depends_on = [
    google_project_service.apis,
    google_compute_subnetwork.web_subnet,
    google_compute_subnetwork.ai_subnet,
    google_compute_subnetwork.db_subnet
  ]
}

# ATTACH PERSISTENT DISK TO DB-01


resource "google_compute_attached_disk" "db_data_attachment" {
  disk        = google_compute_disk.db_data.id
  instance    = google_compute_instance.nodes["db-01"].id
  zone        = var.zone
  project     = var.project_id
  device_name = "rag-data"
  mode        = "READ_WRITE"
}

# outputs

output "vm_private_ips" {
  description = "Private IP addresses of all Group 2 VMs"

  value = {
    for name, instance in google_compute_instance.nodes :
    name => instance.network_interface[0].network_ip
  }
}

output "db_persistent_disk" {
  description = "Persistent disk attached to db-01"

  value = {
    name        = google_compute_disk.db_data.name
    size_gb     = google_compute_disk.db_data.size
    device_name = google_compute_attached_disk.db_data_attachment.device_name
    vm          = google_compute_instance.nodes["db-01"].name
  }
}
