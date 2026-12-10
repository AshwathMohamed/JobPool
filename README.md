# regress ‍

> A tiny Bash job runner I built to find out what Bash can *really* do.

Give it a list of commands. It runs them **two at a time**, kills the ones that
hang, retries the ones that fail, and tells you at the end who passed, who
failed, and **why** (with similar failures grouped together).

## Try it in 10 seconds

```bash
chmod +x regress.sh
./regress.sh jobs.tsv
```

Needs: Linux, Bash 4+, and the usual tools (`setsid`, `pgrep`, `sed`, `grep`).

## The job file (`jobs.tsv`)

One job per line, three columns separated by **real tab characters**:

```
name <TAB> command <TAB> seconds-allowed
```

```
ok      echo hello world                 5
bad1    echo "disk full on 3"; exit 1    5
hang    sleep 100                        2
```

Blank lines and lines starting with `#` are ignored.

>  Gotcha I hit: if your editor turns tabs into spaces, the file silently
> breaks. Tabs only!

## What it does

1. **Reads** the job file into an array.
2. **Runs jobs in parallel**, max 2 at once (a mini worker pool).
3. **Times them out** with my *own* timeout, not the `timeout` command.
4. **Retries** a failed job once... but **never retries a timeout** (it would just hang again ).
5. **Saves a log** for every job in `logs/`.
6. **Prints a summary** with the last few lines of each failure.
7. **Groups similar failures** so 10 identical errors show up as one.
8. **Cleans up** if you press Ctrl+C: no zombie processes, no leftover temp files.
9. **Exits non-zero** if anything failed (so other scripts can tell).

## Example run

```
pass    ok      (attempts 1)
fail    bad1    (exit 1)
disk full on 3
fail    bad2    (exit 1)
disk full on 7
fail    hang    (exit 124)
fail    quiet   (exit 1)
failure groups:
1 job(s): exit 1, no output
    quiet
1 job(s): timed out
    hang
2 job(s): disk full on N
    bad1 bad2
pass 1  fail 4
```
