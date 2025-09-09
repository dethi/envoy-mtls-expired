// main.go
//
// This Go application implements a gRPC server with mTLS enabled.
// It requires and verifies client certificates signed by the trusted CA.

package main

import (
	"crypto/tls"
	"crypto/x509"
	"log"
	"net"
	"os"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/reflection"
	"google.golang.org/grpc/status"

	pb "github.com/dethi/envoy_hck/protos"
)

type server struct {
	pb.UnimplementedTimeServiceServer
}

func (s *server) StreamTime(req *pb.TimeRequest, stream pb.TimeService_StreamTimeServer) error {
	log.Println("StreamTime request received")
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-stream.Context().Done():
			log.Println("Client disconnected")
			return nil
		case t := <-ticker.C:
			if err := stream.Send(&pb.TimeResponse{CurrentTime: t.Format(time.RFC3339)}); err != nil {
				log.Printf("Error sending time: %v", err)
				return status.Errorf(codes.Internal, "failed to send time: %v", err)
			}
			log.Printf("Sent time: %s", t.Format(time.RFC3339))
		}
	}
}

func main() {
	// --- Load TLS credentials ---
	serverCert, err := tls.LoadX509KeyPair("certs/server.crt", "certs/server.key")
	if err != nil {
		log.Fatalf("failed to load server cert: %v", err)
	}

	caCert, err := os.ReadFile("certs/client-ca.crt")
	if err != nil {
		log.Fatalf("failed to read client ca cert: %v", err)
	}
	caCertPool := x509.NewCertPool()
	caCertPool.AppendCertsFromPEM(caCert)

	tlsConfig := &tls.Config{
		Certificates: []tls.Certificate{serverCert},
		ClientCAs:    caCertPool,
		ClientAuth:   tls.RequireAndVerifyClientCert, // Require clients to present a cert from our CA
	}

	creds := credentials.NewTLS(tlsConfig)

	// --- gRPC Server ---
	lis, err := net.Listen("tcp", ":50051")
	if err != nil {
		log.Fatalf("failed to listen: %v", err)
	}
	s := grpc.NewServer(grpc.Creds(creds)) // Apply TLS credentials to the server

	pb.RegisterTimeServiceServer(s, &server{})
	reflection.Register(s)

	log.Println("gRPC server with mTLS listening at", lis.Addr())
	if err := s.Serve(lis); err != nil {
		log.Fatalf("failed to serve: %v", err)
	}
}
