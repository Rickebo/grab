FROM --platform=$BUILDPLATFORM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd/ cmd/
COPY internal/ internal/
ARG TARGETOS
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath -ldflags="-s -w" -o /grabd ./cmd/grabd

FROM alpine:3.23
RUN mkdir /data && chown 65532:65532 /data
COPY --from=build /grabd /usr/local/bin/grabd
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/grabd"]
CMD ["-data", "/data"]
