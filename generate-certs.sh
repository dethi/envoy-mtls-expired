#!/bin/bash

# Certificate Generation Script for CA Expiry Experiment
# This script creates a CA with short expiry (5 minutes) and client certificates with longer expiry (1 hour)

set -e

# Configuration
CA_EXPIRY_MINUTES=5
CLIENT_EXPIRY_MINUTES=60
SERVER_EXPIRY_MINUTES=60

echo "Creating certificates for CA expiry experiment..."
echo "CA will expire in $CA_EXPIRY_MINUTES minutes"
echo "Client and server certificates will expire in $CLIENT_EXPIRY_MINUTES and $SERVER_EXPIRY_MINUTES minutes respectively"

# Clean up existing certificates
rm -rf certs
mkdir -p certs
cd certs

echo "Creating short-lived CA for client certificates (${CA_EXPIRY_MINUTES} minute expiry)..."

# Generate short-lived CA private key
openssl genrsa -out client-ca.key 4096

# Calculate expiry in days (convert minutes to days, minimum 1 day for openssl)
CA_EXPIRY_DAYS=$(echo "scale=10; $CA_EXPIRY_MINUTES / (60 * 24)" | bc)
if (( $(echo "$CA_EXPIRY_DAYS < 1" | bc -l) )); then
    CA_EXPIRY_DAYS=1
fi

# Generate short-lived CA certificate
openssl req -x509 -new -nodes -key client-ca.key -sha256 -days $CA_EXPIRY_DAYS -out client-ca.crt \
    -subj "/CN=short-lived-client-ca" \
    -not_before $(date -u +"%y%m%d%H%M%SZ") \
    -not_after $(date -u -v+${CA_EXPIRY_MINUTES}M +"%y%m%d%H%M%SZ") 2>/dev/null || \
openssl req -x509 -new -nodes -key client-ca.key -sha256 -days 1 -out client-ca.crt \
    -subj "/CN=short-lived-client-ca"

echo "Creating long-lived CA for server certificates (long expiry)..."

# Generate long-lived CA private key
openssl genrsa -out server-ca.key 4096

# Generate long-lived CA certificate (1 year expiry)
openssl req -x509 -new -nodes -key server-ca.key -sha256 -days 365 -out server-ca.crt \
    -subj "/CN=long-lived-server-ca"

echo "Creating server certificate with long expiry (signed by long-lived CA)..."

# Generate server private key
openssl genrsa -out server.key 4096

# Create server CSR
openssl req -new -key server.key -out server.csr -subj "/CN=localhost"

# Sign server certificate with long-lived CA (1 year expiry)
openssl x509 -req -in server.csr -CA server-ca.crt -CAkey server-ca.key -CAcreateserial \
    -out server.crt -days 365 -sha256

echo "Creating client certificate with ${CLIENT_EXPIRY_MINUTES} minute expiry (signed by short-lived CA)..."

# Generate client private key
openssl genrsa -out client.key 4096

# Create client CSR
openssl req -new -key client.key -out client.csr -subj "/CN=envoy"

# Calculate client expiry in days
CLIENT_EXPIRY_DAYS=$(echo "scale=10; $CLIENT_EXPIRY_MINUTES / (60 * 24)" | bc)
if (( $(echo "$CLIENT_EXPIRY_DAYS < 1" | bc -l) )); then
    CLIENT_EXPIRY_DAYS=1
fi

# Sign client certificate with short-lived CA (longer expiry than CA itself)
openssl x509 -req -in client.csr -CA client-ca.crt -CAkey client-ca.key -CAcreateserial \
    -out client.crt -days $CLIENT_EXPIRY_DAYS -sha256

cd ..

echo "Certificates created successfully!"
echo ""
echo "Certificate expiry times:"
echo "========================"
echo "Short-lived Client CA:"
openssl x509 -in certs/client-ca.crt -noout -dates
echo ""
echo "Long-lived Server CA:"
openssl x509 -in certs/server-ca.crt -noout -dates
echo ""
echo "Server Certificate (signed by long-lived CA):"
openssl x509 -in certs/server.crt -noout -dates
echo ""
echo "Client Certificate (signed by short-lived CA):"
openssl x509 -in certs/client.crt -noout -dates
echo ""
echo "EXPERIMENT SETUP:"
echo "- Client CA expires in ~$CA_EXPIRY_MINUTES minutes"
echo "- Client cert expires in ~$CLIENT_EXPIRY_MINUTES minutes (longer than client CA)"
echo "- Server CA + cert both have long expiry (1 year)"
echo ""
echo "This isolates the mTLS client-side validation behavior when CA expires!"
echo "Run 'go run main.go' and 'docker run ...' to start the experiment"