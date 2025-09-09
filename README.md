# Envoy mTLS CA Expiry Experiment

This project demonstrates what happens when a self-signed Certificate Authority (CA) expires before the mTLS certificates issued by that CA. This is useful for testing certificate validation behavior in Envoy and Go gRPC applications.

## Prerequisites

- [Go](https://golang.org/doc/install) installed.
- [Protocol Buffers v3](https://grpc.io/docs/protoc-installation/) installed.
- Go plugins for protocol buffers:
  ```bash
  go install google.golang.org/protobuf/cmd/protoc-gen-go@v1.28
  go install google.golang.org/grpc/cmd/protoc-gen-go-grpc@v1.2
  ```
- [Docker](https://docs.docker.com/get-docker/) to run Envoy.
- `openssl` command-line tool and `bc` calculator.

## Experiment Setup

1.  **Generate Certificates with Short CA Expiry:**

    The key to this experiment is creating a CA that expires quickly while the certificates it issues have longer validity periods.

    ```bash
    ./generate-certs.sh
    ```

    This script creates:
    - **Short-lived client CA** that expires in **5 minutes**
    - **Long-lived server CA** that expires in **1 year**
    - **Client certificate** (for Envoy) signed by short-lived CA, expires in **1 hour**
    - **Server certificate** (for Go app) signed by long-lived CA, expires in **1 year**

2.  **Generate Go code from Protobuf (if needed):**

    ```bash
    protoc --go_out=. --go_opt=paths=source_relative \
        --go-grpc_out=. --go-grpc_opt=paths=source_relative \
        protos/time.proto
    ```

3.  **Install Go Dependencies:**
    ```bash
    go mod tidy
    ```

## Running the Experiment

1.  **Start the Go Application:**
    In one terminal, run the Go server. It will automatically load the certificates from the `certs` directory.

    ```bash
    go run main.go
    ```

2.  **Start Envoy:**
    In a second terminal, run Envoy using Docker. Mount both the configuration and certificates.
    ```bash
    docker run --rm -it -p 8080:8080 -p 9901:9901 --network="host" \
        -v $(pwd)/envoy.yml:/etc/envoy/envoy.yaml \
        -v $(pwd)/certs:/etc/envoy/certs \
        envoyproxy/envoy:v1.22.0
    ```

3.  **Monitor the Experiment:**
    Watch the logs from both the Go application and Envoy. Initially, everything should work fine.

## Testing and Observing the Experiment

### Initial Testing (CA still valid)

1.  **Install `grpcurl`:**

```bash
go install github.com/fullstorydev/grpcurl/cmd/grpcurl@latest
```

2.  **Test the Service Initially:**
    This should work fine while the CA is still valid:

```bash
# Connect to Envoy, Envoy connect to the app
grpcurl \
    -plaintext \
    -d '{}' \
    localhost:8080 time.TimeService/StreamTime

# Connect to the app directly
grpcurl \
    -vv \
    -insecure \
    -cert certs/client.crt \
    -key certs/client.key \
    -d '{}' \
    localhost:50051 time.TimeService/StreamTime

# Connect to the app directly using OpenSSL
SSLKEYLOGFILE=/tmp/sslkeys.log openssl s_client \
    -connect localhost:50051 \
    -cert certs/client.crt \
    -key certs/client.key \
    -trace
```

### Observing CA Expiry Effects

**Expected Behavior:**
- **Initially (0-5 minutes)**: Everything works normally
- **After 5 minutes**: Client CA expires, but client certificates are still valid
- **Key Question**: What happens when Go server tries to validate Envoy's client certificate against an expired CA?

**Things to Monitor:**
1. Existing gRPC streaming connections - do they continue working?
2. New connection attempts - do they fail immediately?
3. Envoy logs - what errors appear when CA expires?
4. Go application logs - how does it handle CA expiry?

**Check Certificate Status:**
```bash
# Check when client CA expires (the critical one)
openssl x509 -in certs/client-ca.crt -noout -dates

# Check when client cert expires
openssl x509 -in certs/client.crt -noout -dates

# Check server CA and cert (should be long-lived)
openssl x509 -in certs/server-ca.crt -noout -dates
openssl x509 -in certs/server.crt -noout -dates
```

## Expected Results

This experiment should help answer questions like:

1. **Do established mTLS connections survive CA expiry?**
2. **Can new connections be established with valid certificates after CA expires?**
3. **How do different TLS implementations handle this scenario?**
4. **What error messages are logged when CA expiry is detected?**

## Notes

- The certificate generation script (`generate-certs.sh`) handles the complexity of creating certificates with precise expiry timing
- You may need to adjust the timing values in the script for different experiment durations
- Watch both Envoy and Go logs carefully - the behavior may differ between existing and new connections
- This scenario could occur in real-world deployments where CA certificates are not renewed properly

## Troubleshooting

If you need to regenerate certificates during the experiment:
```bash
./generate-certs.sh
# Then restart both Go app and Envoy
```
