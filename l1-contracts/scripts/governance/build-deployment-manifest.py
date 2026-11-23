#!/usr/bin/env python3
"""Combine Foundry's two L1 governance runs with their matching compiler artifacts."""

import argparse
import json
from pathlib import Path


PART_1 = {
    "TimelockController": ("tokenTimelock", "govOpsTimelock", "overrideTimelock"),
    "ZkTokenGovernor": ("tokenGovernor",),
    "ZkGovOpsGovernor": ("govOpsGovernor",),
    "ZkProtocolGovernor": ("supermajorityGovernor",),
}
PART_2 = {
    "TimelockController": ("protocolTimelock",),
    "CouncilERC20": ("councilToken",),
    "ZkProtocolUpgradeCouncilGovernor": ("councilGovernor",),
    "ZkProtocolUpgradeVetoGovernor": ("vetoGovernor",),
}


def load_json(path):
    return json.loads(path.read_text())


def read_run(path):
    run = load_json(path)
    transactions = run["transactions"]
    receipts = {receipt["transactionHash"]: receipt for receipt in run["receipts"]}
    hashes = [transaction["hash"] for transaction in transactions]
    if not transactions:
        raise ValueError(f"{path}: empty deployment run")
    if all(tx_hash is None for tx_hash in hashes) and not receipts:
        return run, "dry-run"
    if (
        not all(hashes)
        or set(hashes) != receipts.keys()
        or any(int(receipt["status"], 16) != 1 for receipt in receipts.values())
    ):
        raise ValueError(f"{path}: every broadcast transaction must have a successful receipt")
    for transaction in transactions:
        if transaction["transactionType"] != "CREATE":
            continue
        receipt_address = receipts[transaction["hash"]]["contractAddress"]
        if not receipt_address or receipt_address.lower() != transaction["contractAddress"].lower():
            raise ValueError(f"{path}: creation receipt does not match the recorded address")
    return run, "broadcast"


def match_artifact(name, initcode, out):
    matches = []
    for path in sorted(out.rglob(f"{name}.json")):
        artifact = load_json(path)
        code = bytes.fromhex(artifact["bytecode"]["object"].removeprefix("0x"))
        if code and initcode.startswith(code):
            matches.append((path, artifact, initcode[len(code):]))
    if not matches:
        raise ValueError(f"{out}: no {name} artifact matches the creation bytecode")
    if len(matches) == 1:
        return matches[0]

    # Foundry can emit the same build under both absolute and relative source paths.
    # Accept duplicates only when their source contents, settings and constructor bytes agree.
    signature = artifact_signature(matches[0][1])
    args = matches[0][2]
    if any(artifact_signature(artifact) != signature or candidate != args for _, artifact, candidate in matches[1:]):
        raise ValueError(f"{out}: multiple distinct {name} artifacts match the creation bytecode")
    return min(
        matches,
        key=lambda match: Path(next(iter(match[1]["metadata"]["settings"]["compilationTarget"]))).is_absolute(),
    )


def artifact_signature(artifact):
    metadata = artifact["metadata"]
    settings = metadata["settings"].copy()
    targets = sorted(settings.pop("compilationTarget").values())
    hashes = sorted(source["keccak256"] for source in metadata["sources"].values())
    return metadata["compiler"], settings, targets, hashes


def deployment_contracts(run, layout, out):
    contracts = {}
    constructors = {}
    counts = dict.fromkeys(layout, 0)
    for transaction in run["transactions"]:
        if transaction["transactionType"] != "CREATE":
            continue
        name = transaction["contractName"]
        if name not in layout or counts[name] == len(layout[name]):
            raise ValueError(f"unexpected creation in governance run: {name}")
        label = layout[name][counts[name]]
        counts[name] += 1
        initcode = bytes.fromhex(transaction["transaction"]["input"].removeprefix("0x"))
        path, artifact, args = match_artifact(name, initcode, out)
        metadata = artifact["metadata"]
        source, contract_name = next(iter(metadata["settings"]["compilationTarget"].items()))
        contracts[label] = {
            "address": transaction["contractAddress"],
            "transactionHash": transaction["hash"],
            "contract": f"{source}:{contract_name}",
            "artifact": path.relative_to(out).as_posix(),
            "constructorArguments": "0x" + args.hex(),
            "compiler": metadata["compiler"]["version"],
            "settings": metadata["settings"],
            "sourceHashes": {name: entry["keccak256"] for name, entry in metadata["sources"].items()},
        }
        inputs = next(entry["inputs"] for entry in artifact["abi"] if entry["type"] == "constructor")
        constructors[label] = (inputs, args)
    if any(counts[name] != len(labels) for name, labels in layout.items()):
        raise ValueError("the deployment run is missing expected contract creations")
    return contracts, constructors


def constructor_address(constructor, field):
    inputs, args = constructor
    offset = 0
    # These governors take either flat arguments or one dynamic constructor struct.
    if inputs[0]["type"] == "tuple":
        offset = int.from_bytes(args[:32], "big")
        inputs = inputs[0]["components"]
    for index, argument in enumerate(inputs):
        if argument["name"] == field and argument["type"] == "address":
            cursor = offset + 32 * index
            word = args[cursor:cursor + 32]
            if len(word) == 32 and word[:12] == bytes(12):
                return "0x" + word[12:].hex()
    raise ValueError(f"missing address constructor argument: {field}")


def verify_wiring(contracts, constructors):
    zk_token = constructor_address(constructors["supermajorityGovernor"], "_token")
    expected = [
        ("tokenGovernor", "token", zk_token),
        ("tokenGovernor", "timelock", contracts["tokenTimelock"]["address"]),
        ("govOpsGovernor", "token", zk_token),
        ("govOpsGovernor", "timelock", contracts["govOpsTimelock"]["address"]),
        ("supermajorityGovernor", "_timelock", contracts["overrideTimelock"]["address"]),
        ("councilGovernor", "_councilToken", contracts["councilToken"]["address"]),
        ("vetoGovernor", "token", zk_token),
        ("vetoGovernor", "vetoOverrideRole", contracts["overrideTimelock"]["address"]),
        ("vetoGovernor", "timelock", contracts["protocolTimelock"]["address"]),
        ("vetoGovernor", "council", contracts["councilGovernor"]["address"]),
    ]
    for contract, field, address in expected:
        if constructor_address(constructors[contract], field) != address.lower():
            raise ValueError(f"the deployment records disagree on {contract}.{field}")
    return zk_token


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--part1", required=True, type=Path, help="Foundry run JSON for DeployL1Governors")
    parser.add_argument("--part2", required=True, type=Path, help="Foundry run JSON for Council and Veto")
    parser.add_argument("--governance-out", required=True, type=Path, help="0.8.24 build artifacts from part 1")
    parser.add_argument("--council-out", required=True, type=Path, help="0.8.30 build artifacts from part 2")
    args = parser.parse_args()
    try:
        part1, mode = read_run(args.part1)
        part2, part2_mode = read_run(args.part2)
        if part1["chain"] != part2["chain"] or mode != part2_mode:
            raise ValueError("both runs must use the same chain and deployment mode")
        governors, governor_constructors = deployment_contracts(part1, PART_1, args.governance_out)
        council, council_constructors = deployment_contracts(part2, PART_2, args.council_out)
        contracts = governors | council
        zk_token = verify_wiring(contracts, governor_constructors | council_constructors)
        manifest = {
            "chainId": part1["chain"],
            "mode": mode,
            "l1ZkToken": zk_token,
            "sourceRevisions": {"part1": part1.get("commit"), "part2": part2.get("commit")},
            "contracts": contracts,
            "transactions": {
                phase: [
                    {key: tx.get(key) for key in ("hash", "transactionType", "contractAddress", "function", "arguments")}
                    for tx in run["transactions"]
                ]
                for phase, run in (("part1", part1), ("part2", part2))
            },
        }
    except (OSError, KeyError, TypeError, ValueError, StopIteration) as error:
        parser.exit(1, f"Cannot build governance manifest: {error}\n")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
