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

## MPC operations

The application gives the velox Planner one operation for each op-depth. One
epoch of transfers uses three op-depths, however many transfers it holds:

| op-depth (each epoch) | Planner operation | what it computes |
|---|---|---|
| 1 | `Compare` | for each transfer, `x = [balance_from < amount]` (not enough funds) and `y = [amount < 0]`, all in one op-depth |
| 2 | `Mul` | `ok = (1 − x) · (1 − y)`: 1 if the transfer is allowed |
| 3 | `Mul` | `δ = ok · amount`: the amount that moves (0 for a rejected transfer) |
| — | local | `balance_from −= δ`, `balance_to += δ` (additions need no communication) |

An epoch takes 10 rounds at m61base and 9 at m31base. This count includes the
two `Mul` rounds. Balances and amounts must stay inside the domain of the
comparison, `|v| < 2^{p_bits−2}`. The final balances are the output wires.

The engine runs these steps around the operations of every run:

- **Preprocessing:** random double sharings for the multiplications (made with
  ACSS and agreed with ACS), random wires and random bits, and the edaBits that
  the comparison and truncation operations use.
- **Inputs:** each party deals the balances of its accounts and the amounts
  of the transfers that its accounts send, as secret sharings (ACSS).
- **Verification:** at the end, the engine checks all multiplications and all
  reveals, before it opens any output.
- **Output:** the output wires are opened to every party.

## Benchmark

`scripts/bench_erc20.py run` makes ledgers and inputs for each point, runs the
10-party configuration, checks every party's final balances against the
transfers done in the clear, and writes one CSV row for each run
(`logs/bench_erc20.csv`). `scripts/bench_erc20.py report` prints the medians.

### Local results

We measured on 2026-12-07 on one Apple M5 laptop (10 cores, 16 GB, macOS).
All 10 parties and the syncer ran on this machine with `--comp 10`. The engine
was velox `83ab98b` (the pinned commit), built with rustc 1.97.1 in release
mode. The command was `scripts/bench_erc20.py run --reps 3`, one point at a
time.

Each time is the median of 3 runs, in milliseconds, at the (n − t)-th party.
The times come from the phase latencies of the syncer. `T × E` is `T`
transfers in each epoch and `E` epochs.

| field | T × E | rounds | edaBits | tuples verified | preprocessing | online | verification | output | total |
|---|---|---|---|---|---|---|---|---|---|
| m61base | 1 × 1 | 10 | 2 | 346 | 153 | 20 | 16 | 34 | 223 |
| m61base | 64 × 1 | 10 | 128 | 18,992 | 229 | 34 | 38 | 36 | 337 |
| m61base | 1024 × 1 | 10 | 2,048 | 303,152 | 910 | 154 | 156 | 48 | 1,267 |
| m61base | 1024 × 4 | 40 | 8,192 | 1,212,464 | 3,423 | 613 | 698 | 54 | 4,798 |
| m61base | 4096 × 1 | 10 | 8,192 | 1,212,464 | 3,362 | 526 | 737 | 120 | 4,748 |
| m31base | 1 × 1 | 9 | 2 | 198 | 193 | 18 | 16 | 39 | 268 |
| m31base | 64 × 1 | 9 | 128 | 9,520 | 207 | 25 | 35 | 39 | 321 |
| m31base | 1024 × 1 | 9 | 2,048 | 151,600 | 459 | 89 | 107 | 57 | 740 |
| m31base | 1024 × 4 | 36 | 8,192 | 606,256 | 1,167 | 362 | 331 | 49 | 1,907 |
| m31base | 4096 × 1 | 9 | 8,192 | 606,256 | 1,208 | 248 | 308 | 85 | 1,838 |

- Every balance that a party printed was correct, in all 30 runs.
- In 2 runs (1024 × 1), 1 or 2 parties did not print their balances before
  the benchmark stopped the run. One of these runs logged "Coins unavailable"
  in the binary agreement. This is a known limit of the engine (a fixed number
  of consensus coins).
- An epoch needs the same number of rounds at any width: 10 at m61base and
  9 at m31base. The 1024 × 4 point and the 4096 × 1 point do the same work,
  in 4 times and 1 time the rounds. On one machine there is no network
  latency, so their times are almost the same.
