#!/usr/bin/env bash
# Runs erc20 on the local machine: one syncer and {num_parties} parties.
#
#   scripts/test.sh {num_parties} {label} {comp} [rand_batches]
#
# {label} only names the log files. {comp} must be at least 2; use 10.
# LEDGER (default testdata/erc20/example.ledger), FIELD (m61base or m31base,
# default m61base), TESTDIR (default testdata/{num_parties}) and TYPE (build
# profile, default release) override the defaults.

killall erc20 &> /dev/null

TESTDIR=${TESTDIR:="testdata/$1"}
TYPE=${TYPE:="release"}
FIELD=${FIELD:="m61base"}
LEDGER=${LEDGER:="testdata/erc20/example.ledger"}

# Optional 4th arg: number of random-sharing sub-batches (--rand-batches).
RAND_BATCHES_ARG=${4:+--rand-batches $4}

mkdir -p logs

./target/$TYPE/erc20 \
    --config $TESTDIR/nodes-0.json \
    --ip ip_file \
    --protocol sync \
    --syncer $TESTDIR/syncer \
    --ledger $LEDGER \
    --comp $3 \
    --field $FIELD \
    $RAND_BATCHES_ARG \
    --byzantine false > logs/syncer_n_$1_$2_$3.log &

for((i=0;i<$1;i++)); do
./target/$TYPE/erc20 \
    --config $TESTDIR/nodes-$i.json \
    --ip ip_file \
    --protocol mpc \
    --syncer $TESTDIR/syncer \
    --ledger $LEDGER \
    --comp $3 \
    --field $FIELD \
    $RAND_BATCHES_ARG \
    --byzantine false > logs/party-$i-n_$1_$2_$3.log &
done
