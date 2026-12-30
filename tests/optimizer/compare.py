"""compare.py FIRST LAST COMMAND...: compare the optimizer with the interpreter.

COMMAND is "birnam live" with its options.  Each random program runs in the
interpreter, and then with machine code after 1, 3, 8 and 20 calls.  The output
must not change.  Optimized code needs less stack, so after the first full stack
of the interpreter the output can be different.
"""

import resource
import subprocess
import sys

SECONDS = 10

# make raises the limit for the stack.  A small stack makes overflows fast.
_, most = resource.getrlimit(resource.RLIMIT_STACK)
resource.setrlimit(resource.RLIMIT_STACK, (2 * 1024 * 1024, most))

first, last, command = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3:]


def run(file, *options):
    """The lines of the output, or None after the time limit."""
    try:
        done = subprocess.run([*command, *options, file], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=SECONDS)
    except subprocess.TimeoutExpired:
        return None
    return done.stdout.split(b"\n")


failures = skipped = 0
for seed in range(first, last + 1):
    file = f"build/optimizer/random{first}.st"
    with open(file, "w") as output:
        subprocess.run([sys.executable, "tests/optimizer/generate.py", str(seed)], stdout=output, check=True)
    expected = run(file, "-n")
    if expected is None:
        skipped += 1
        continue
    if len(expected) < 100:
        print(f"FAIL: random program {seed} does not run")
        failures += 1
        continue
    full = [i for i, line in enumerate(expected) if b"stackOverflow" in line]
    if full:
        del expected[full[0]:]
    for calls in (1, 3, 8, 20):
        found = run(file, "-e", "-m", str(calls))
        if found is None or found[: len(expected)] != expected:
            print(f"FAIL: random program {seed} after {calls} calls")
            failures += 1

if skipped:
    print(f"{skipped} programs from {first} to {last} are too slow")
sys.exit(failures > 0)
