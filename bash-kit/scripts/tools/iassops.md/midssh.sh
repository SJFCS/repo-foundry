#!/bin/bash

cmd=$(cat <<EOF | fzf --with-nth=1 --delimiter="|" | cut -d"|" -f2-
jump1                        :172.29.26.70        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost"
jump2(super)                 :172.28.25.40        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.25.40 bash -l'"
rancher-tyy-arm-njb          :172.18.66.2         | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.18.66.2 bash -l'"
rancher-tyy-arm-whb          :172.21.66.1         | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.21.66.1 bash -l'"
rancher-nj                   :172.28.45.11        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.45.11 bash -l'"
rancher-njb                  :172.28.45.213       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.45.213 bash -l'"
rancher-wh                   :172.25.48.14        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.48.14 bash -l'"
rancher-whb                  :172.25.48.23        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.48.23 bash -l'"
bcos2-mid01-nj               :172.28.32.171       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.32.171 bash -l'"
bcos2-mid01-wh               :172.25.32.54        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.32.54 bash -l'"
dubbo-admin-sh:bcos-mid-01   :172.28.192.23       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.192.23 bash -l'"

EOF
)

if [ -n "$cmd" ]; then
    eval "$cmd"
fi
# ssh -J user1@host1,user2@host2 user3@target
