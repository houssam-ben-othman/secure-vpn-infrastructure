#!/bin/bash

# What to do when we stop
stop_vpn() {
    echo "Stopping the VPN"
    wg-quick down wg0
    exit
}

# When Docker says "stop", run stop_vpn
trap stop_vpn TERM

echo "Removing the old VPN"
ip link delete wg0

echo "Starting the VPN"
wg-quick up wg0

echo "Waiting"
sleep infinity &
wait
