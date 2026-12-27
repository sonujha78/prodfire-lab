terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "3.6.2"
    }
  }
}

provider "docker" {}

resource "docker_image" "node_exporter" {
  name         = "prom/node-exporter:v1.8.2"
  keep_locally = true
}

resource "docker_container" "node_exporter" {
  name    = "prodfire-node-exporter"
  image   = docker_image.node_exporter.image_id
  restart = "unless-stopped"
  command = ["--path.rootfs=/host"]

  networks_advanced {
    name    = "prodfire_default"
    aliases = ["node-exporter"]
  }

  volumes {
    host_path      = "/"
    container_path = "/host"
    read_only      = true
  }
}
