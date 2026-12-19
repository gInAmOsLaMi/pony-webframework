# Record: ponyc-llm-skills — fleet-pipeline branch

status: audited
verdict: contributed-branch
summary: Fork of ponylang/ponyc-llm-skills, branch add-fleet-pipeline. Adds fleet-pipeline skill with three reference files (spawn-contract, audit-protocol, 0.78-api-drift) and supporting record infrastructure.

## Inputs

- pristine clone: ponylang repo under /home/pony/aslacradio/ponylang/ (read-only; file inventory verified before spawning)
- factory: fleet/_shared/rules/ and fleet/_templates/record/ (spawn-contract, audit-protocol, 0.78-api-drift, bug-hunt)

## Process

1. Spawn per fleet-pipeline/references/spawn-contract.md.
2. Pony writes: code/ re-implementation, README.md (short), references/ files.
3. Audit per fleet-pipeline/references/audit-protocol.md.

## Outputs

- fleet-pipeline/references/ : spawn-contract.md, audit-protocol.md, 0.78-api-drift.md
- VERIFICATION.md (captured output from this session)