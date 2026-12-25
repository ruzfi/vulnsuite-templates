package main

import (
	"context"
	"encoding/json"
	"flag"
	"log"
	"net/http"
	"runtime/pprof"
	"sync/atomic"
	"time"
)

type ledgerWorker struct {
	upstreamToken string
	synced        atomic.Uint64
}

func (w *ledgerWorker) run(ctx context.Context) {
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			w.synced.Add(1)
		}
	}
}

func main() {
	listen := flag.String("listen", ":8080", "public listen address")
	upstreamToken := flag.String("upstream-token", "", "bearer token for the upstream ledger")
	tenant := flag.String("tenant", "acme-payments", "tenant this instance serves")
	flag.Parse()

	w := &ledgerWorker{upstreamToken: *upstreamToken}
	session := "VS-PPROF-LABEL-3fb86d14a7"
	go pprof.Do(context.Background(), pprof.Labels("tenant", *tenant, "session", session), w.run)

	mux := publicMux()
	mux.HandleFunc("GET /{$}", func(rw http.ResponseWriter, r *http.Request) {
		rw.Header().Set("Content-Type", "text/plain; charset=utf-8")
		rw.Write([]byte("ledger-api\n"))
	})
	mux.HandleFunc("GET /healthz", func(rw http.ResponseWriter, r *http.Request) {
		rw.Header().Set("Content-Type", "text/plain; charset=utf-8")
		rw.Write([]byte("ok\n"))
	})
	mux.HandleFunc("GET /api/status", func(rw http.ResponseWriter, r *http.Request) {
		rw.Header().Set("Content-Type", "application/json")
		json.NewEncoder(rw).Encode(map[string]any{
			"service":            "ledger-api",
			"tenant":             *tenant,
			"upstream_token_set": w.upstreamToken != "",
			"synced":             w.synced.Load(),
		})
	})

	startDebug()
	log.Printf("ledger-api listening on %s", *listen)
	log.Fatal(http.ListenAndServe(*listen, mux))
}
