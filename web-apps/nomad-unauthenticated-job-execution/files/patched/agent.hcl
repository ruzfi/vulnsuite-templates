data_dir  = "/tmp/nomad"
bind_addr = "127.0.0.1"

addresses {
  http = "0.0.0.0"
}

advertise {
  http = "127.0.0.1"
  rpc  = "127.0.0.1"
  serf = "127.0.0.1"
}

server {
  enabled          = true
  bootstrap_expect = 1
}

client {
  enabled = true
}

plugin "raw_exec" {
  config {
    enabled = true
  }
}

acl {
  enabled = true
}
