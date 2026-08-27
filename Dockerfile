FROM ubuntu:22.04

RUN apt update && apt install -y wireguard iproute2 iptables

COPY wg0.conf /etc/wireguard/wg0.conf

CMD wg-quick up wg0 && sleep infinity
