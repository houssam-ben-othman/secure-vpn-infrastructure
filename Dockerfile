# Start from Ubuntu
FROM ubuntu:22.04

# Install the VPN tools
RUN apt-get update && apt-get install -y --no-install-recommends wireguard-tools iproute2 iptables

# Add our script
COPY entrypoint.sh /entrypoint.sh

# Run our script
CMD ["bash", "/entrypoint.sh"]
