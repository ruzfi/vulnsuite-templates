package main

import (
	"log"
	"net/http"
	_ "net/http/pprof"
)

func publicMux() *http.ServeMux { return http.NewServeMux() }

func startDebug() {
	go func() { log.Fatal(http.ListenAndServe("127.0.0.1:6060", nil)) }()
}
