# Build from the repo root: the generated gRPC code is the Go module in app/proto (tech 0009).
FROM golang:1.27 AS build
WORKDIR /src
COPY app/proto app/proto
COPY app/backend/core/go.mod app/backend/core/go.sum app/backend/core/
RUN cd app/backend/core && go mod download
COPY app/backend/core app/backend/core
RUN cd app/backend/core && CGO_ENABLED=0 go build -trimpath -o /core ./cmd/core

# Static binary, CA certificates for the cloud databases, non-root user.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /core /usr/local/bin/core
# No config file in the image: the environment configures it.
# [::] listens on IPv4 and IPv6: Railway's private network uses both (tech 0012).
ENV GRPC_ADDR=[::]:8080
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/core"]
