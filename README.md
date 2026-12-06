# Private ERC20 payments

Private ERC20 payments with secure multi-party computation. The account balances
and the transfer amounts are secret-shared. The senders and the receivers are
public. Each transfer is checked for funds and for its sign with secure
comparisons: a transfer that overdraws or has a negative amount moves nothing.
See `src/lib.rs`.

The application runs on the [velox](https://github.com/scalable-mpc/velox) MPC
engine, through its Planner. It was in the velox repository as `apps/erc20` until
2026-12; this repository keeps its history.

Fields: `m61base` (default) and `m31base`.

## Engine version

`Cargo.toml` pins velox to one commit (`rev`), and `Cargo.lock` is committed.
To move to a newer engine, change `rev`, run `cargo update -p velox`, and run the
checks below.

### Use a local velox checkout

To build against a local velox, put this in `.cargo/config.toml` (do not commit
it):

```toml
[patch."https://github.com/scalable-mpc/velox.git"]
velox = { path = "../velox/velox" }
```

## Build

```bash
cargo build --release
cargo test --release
```

## Run on one machine

1. **Configuration files.** Build the velox `config` binary at the pinned commit,
   and generate the files for `n` parties. The scripts read them from
   `testdata/<n>/`. The command also writes `ip_file` in the current directory.

   ```bash
   cargo install --git https://github.com/scalable-mpc/velox.git --rev 83ab98bbb0f1d962ec55970152a92d76fa65c279 config
   mkdir -p testdata/10
   config --base_port 15000 --client_base_port 19000 --client_run_port 19500 --NumNodes 10 --blocksize 100 --delay 100 --target testdata/10/ --local true
   ```

2. **Inputs.** Each party reads `testdata/inputs/erc20_input_<id>.txt`: first the
   balances of its accounts, then the amounts of the transfers that its accounts
   send, one number per line. Account `a` belongs to party `a mod n`. A party
   without a file uses zeros. This gives each party 100 random values in
   `[0, 2^20)`:

   ```bash
   mkdir -p testdata/inputs
   python3 -c "import random
   for i in range(10): open(f'testdata/inputs/erc20_input_{i}.txt', 'w').write(''.join(f'{random.randrange(1 << 20)}\n' for _ in range(100)))"
   ```

3. **Run.** `scripts/test.sh {num_parties} {label} {comp} [rand_batches]`.
   `{label}` only names the logs. `{comp}` must be at least 2; use 10.

   ```bash
   ./scripts/test.sh 10 erc20 10
   FIELD=m31base LEDGER=testdata/erc20/example.ledger ./scripts/test.sh 10 erc20 10
   ```

   `LEDGER`, `FIELD`, `TESTDIR` (configuration folder) and `TYPE` (build
   profile, default `release`) change the defaults.

4. **Results.** The syncer writes the phase latencies to
   `logs/syncer_n_<n>_<label>_<comp>.log`. The run is done when this log shows
   `status {"output"}`. Each party writes `logs/party-<i>-n_<n>_<label>_<comp>.log`,
   which has the line `Erc20: <m> final balances: [...]` with the balance of
   each account after the transfers.

The ledger format: a line `accounts <m>`, then one line `<sender> <receiver>` for
each transfer, in order. Lines that start with `#` are comments. See
`testdata/erc20/example.ledger`.

Note: the generated `nodes-<i>.json` files set `"client_addr": "0.0.0.0:5000"`.
On macOS, the AirPlay Receiver also listens on port 5000, and the syncer then
cannot bind. Turn off the AirPlay Receiver, or change `client_addr` in each
`nodes-<i>.json` to a free port.

## Benchmark

`scripts/bench_erc20.py run` makes ledgers and inputs for each point, runs the
10-party configuration, checks every party's final balances against the
transfers done in the clear, and writes one CSV row for each run
(`logs/bench_erc20.csv`). `scripts/bench_erc20.py report` prints the medians.
