#load balancer

# 1. Reserve global public IP address

resource "google_compute_global_address" "web_lb_ip" {
  name         = "group2-web-lb-ip"
  project      = var.project_id
  address_type = "EXTERNAL"
  ip_version   = "IPV4"

  depends_on = [
    google_project_service.apis
  ]
}

# 2. Create unmanaged instance group
# Initially contains the existing web-01 VM.

resource "google_compute_instance_group" "web_backends" {
  name    = "group2-web-backends"
  project = var.project_id
  zone    = var.zone

  instances = [
    google_compute_instance.nodes["web-01"].self_link
  ]

  named_port {
    name = "http"
    port = 8080
  }

  description = "Web application backend instances"

  depends_on = [
    google_compute_instance.nodes
  ]
}

# 3. create HTTp health check

resource "google_compute_health_check" "web_health" {
  name    = "group2-web-health-check"
  project = var.project_id

  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 8080
    request_path = "/"
  }

  depends_on = [
    google_project_service.apis
  ]
}

# 4, create backend service

resource "google_compute_backend_service" "web_backend" {
  name    = "group2-web-backend-service"
  project = var.project_id

  protocol              = "HTTP"
  port_name             = "http"
  load_balancing_scheme = "EXTERNAL_MANAGED"

  timeout_sec = 30

  health_checks = [
    google_compute_health_check.web_health.id
  ]

  backend {
    group = google_compute_instance_group.web_backends.self_link
  }

  description = "Backend service for Group 2 web application"

  depends_on = [
    google_compute_instance_group.web_backends,
    google_compute_health_check.web_health
  ]
}

# 5. create URL map

resource "google_compute_url_map" "web_url_map" {
  name            = "group2-web-url-map"
  project         = var.project_id
  default_service = google_compute_backend_service.web_backend.id

  description = "Routes incoming HTTP requests to the web backend"
}

# 6. create HTTP target proxy

resource "google_compute_target_http_proxy" "web_http_proxy" {
  name    = "group2-web-http-proxy"
  project = var.project_id

  url_map = google_compute_url_map.web_url_map.id
}

# 7. CREATE GLOBAL FORWARDING RULE

resource "google_compute_global_forwarding_rule" "web_forwarding_rule" {
  name    = "group2-web-forwarding-rule"
  project = var.project_id

  target = google_compute_target_http_proxy.web_http_proxy.id

  ip_address = google_compute_global_address.web_lb_ip.address

  port_range            = "80"
  ip_protocol           = "TCP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  network_tier          = "PREMIUM"

  depends_on = [
    google_compute_backend_service.web_backend
  ]
}

# Outputs

output "load_balancer_public_ip" {
  description = "Public IPv4 address of the Group 2 HTTP Load Balancer"
  value       = google_compute_global_address.web_lb_ip.address
}

output "load_balancer_url" {
  description = "HTTP URL for accessing the Group 2 application"
  value       = "http://${google_compute_global_address.web_lb_ip.address}"
}

output "web_backend_instance_group" {
  description = "Instance group serving web application traffic"
  value       = google_compute_instance_group.web_backends.name
}
