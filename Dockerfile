# docker build -o dist .
FROM debian:trixie-slim AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends emscripten cmake make python3 curl ca-certificates patch \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN OUT=/out WORK=/work ./build.sh

FROM scratch
COPY --from=build /out /
