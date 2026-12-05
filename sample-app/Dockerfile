# Stage 1: Build
FROM golang:1.21-alpine AS builder

WORKDIR /app

COPY go.mod ./
# No dependencies to download, but keep the pattern for future use
# RUN go mod download

COPY main.go index.html ./

RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -ldflags="-s -w" -o /app/server .

# Stage 2: Runtime
FROM gcr.io/distroless/static-debian12

ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION}

COPY --from=builder /app/server /server

USER nonroot:nonroot

EXPOSE 8080

ENTRYPOINT ["/server"]
