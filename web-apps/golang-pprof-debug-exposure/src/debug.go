package main

import (
	"net/http"
	_ "net/http/pprof"
)

func publicMux() *http.ServeMux { return http.DefaultServeMux }

func startDebug() {}
