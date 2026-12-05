# MiniPaaS Preview

A Go HTTP server for MiniPaaS preview environments. Its full-screen dashboard
has source, build, pull-request, file, settings, and preview views. Example
records are not connected to CI or AWS APIs. The Preview view recreates the
original gradient-card landing page for comparison, not as a rollback.
The Workspace view can save a public GitHub repository URL in the current
browser. Leave the deployed-site URL empty to see a "Not deployed yet" state;
add an existing deployed-site URL to display it in an embedded preview. It does
not authorize a GitHub bot, build repository code, or deploy the repository.
View code can read supported text files from public GitHub repositories via
GitHub's unauthenticated API. Private repositories are not supported, and
repository code is displayed as text rather than executed.

## Endpoints

| Path       | Method | Response             |
|------------|--------|----------------------|
| `/`        | GET    | Interactive preview dashboard |
| `/healthz` | GET    | `200 ok` (liveness) |
| `/ready`   | GET    | `200 ready` (readiness) |

## Environment Variables

| Variable    | Description                        | Default       |
|-------------|------------------------------------|---------------|
| `PR_NUMBER` | Pull-request number shown on the dashboard | `N/A` |
| `APP_VERSION` | Build version shown on the dashboard | `dev` |

## Build & Run Locally

```bash
# Build
go build -o server .

# Run
PR_NUMBER=42 APP_VERSION=local ./server
```

The server listens on `:8080`.

## Docker

```bash
# Build the image
docker build --build-arg APP_VERSION=local -t minipaas-preview .

# Run the container
docker run -p 8080:8080 -e PR_NUMBER=42 minipaas-preview
```

The image uses a multi-stage build with a distroless runtime image and runs as a
non-root user for security.
