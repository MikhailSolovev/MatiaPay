# Build from the repo root, like the other services.
FROM golang:1.27 AS build
WORKDIR /src
COPY app/backend/jccstandin .
RUN CGO_ENABLED=0 go build -trimpath -o /jccstandin .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /jccstandin /usr/local/bin/jccstandin
EXPOSE 8081
ENTRYPOINT ["/usr/local/bin/jccstandin"]
