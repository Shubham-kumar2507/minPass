# MiniPaaS Sample App

A minimal Go HTTP server used to demonstrate MiniPaaS preview environments.

## Endpoints

| Path       | Method | Response             |
|------------|--------|----------------------|
| `/`        | GET    | HTML preview page    |
| `/healthz` | GET    | `200 ok` (liveness)  |
| `/ready`   | GET    | `200 ready` (readiness) |

## Environment Variables

| Variable    | Description                        | Default       |
|-------------|------------------------------------|---------------|
| `PR_NUMBER` | Pull-request number shown on the page | `N/A`      |
| `APP_NAME`  | Application name shown on the page    | `sample-app` |

## Build & Run Locally

```bash
# Build
go build -o server .

# Run
PR_NUMBER=42 APP_NAME=my-app ./server
```

The server listens on `:8080`.

## Docker

```bash
# Build the image
docker build -t sample-app .

# Run the container
docker run -p 8080:8080 -e PR_NUMBER=42 -e APP_NAME=my-app sample-app
```

The image uses a multi-stage build with a distroless runtime image and runs as a
non-root user for security.
