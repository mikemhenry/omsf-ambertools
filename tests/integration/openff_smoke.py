"""Exercise the installed wheel through OpenFF, not the source checkout.

This is a standalone integration test (run with python -I), intentionally
separate from the lightweight pytest launcher tests. The bounds below are
sanity checks, not reference AM1-BCC or AM1-Wiberg numerical tolerances.
"""

import json
import shutil
import sys
from importlib.metadata import distribution
from pathlib import Path


PROGRAMS = ("antechamber", "sqm", "am1bcc", "atomtype", "bondtype", "parmchk2")


def check_installation():
    prefix = Path(sys.prefix).resolve()
    records = list((prefix / "conda-meta").glob("*.json"))
    assert records, f"Expected a conda-compatible Pixi environment: {prefix}"
    names = {json.loads(record.read_text())["name"] for record in records}
    assert not any(name == "ambertools" or name.startswith("ambertools-") for name in names), names

    dist = distribution("omsf-ambertools")
    print(f"Testing omsf-ambertools {dist.version} in {prefix}", flush=True)
    installed_files = {dist.locate_file(path).resolve() for path in (dist.files or ())}
    for program in PROGRAMS:
        expected = (prefix / "bin" / program).resolve()
        found = shutil.which(program)
        assert found is not None and Path(found).resolve() == expected, (program, found, expected)
        assert expected in installed_files, f"{program} is not owned by the installed wheel"
        print(f"{program}: {found}", flush=True)

    from ambertools._launcher import amberhome, command_path

    home = amberhome()
    assert home.is_relative_to(prefix), home
    for program in PROGRAMS:
        assert command_path(program) in installed_files, program
    print(f"Wheel AMBERHOME: {home}", flush=True)


def main():
    check_installation()

    import numpy as np
    from openff.toolkit import Molecule, __version__, unit
    from openff.toolkit.utils.toolkits import AmberToolsToolkitWrapper, RDKitToolkitWrapper

    print(f"OpenFF Toolkit {__version__}", flush=True)
    rdkit = RDKitToolkitWrapper()
    assert AmberToolsToolkitWrapper.is_available(), "OpenFF cannot find AmberTools"
    amber = AmberToolsToolkitWrapper()

    # Use OpenFF's public API with the AmberTools wrapper explicitly selected.
    # No fallback to another toolkit or charge model is allowed.
    for smiles, formal_charge in [("CCO", 0), ("C[NH3+]", 1)]:
        molecule = Molecule.from_smiles(smiles, toolkit_registry=rdkit)
        molecule.generate_conformers(n_conformers=1, toolkit_registry=rdkit)
        assert molecule.n_conformers == 1
        print(f"AM1-BCC: {smiles}", flush=True)
        molecule.assign_partial_charges(
            partial_charge_method="am1bcc",
            toolkit_registry=amber,
            use_conformers=molecule.conformers,
            strict_n_conformers=True,
            normalize_partial_charges=False,
        )
        charges = molecule.partial_charges.m_as(unit.elementary_charge)
        print(f"  charges (e): {charges}; total={charges.sum():.8f}", flush=True)
        assert charges.shape == (molecule.n_atoms,), charges
        assert np.isfinite(charges).all(), charges
        assert np.max(np.abs(charges)) > 0.1, charges
        # Check the raw net charge; OpenFF normalization would mask errors here.
        np.testing.assert_allclose(charges.sum(), formal_charge, atol=1e-3, rtol=0)
        if smiles == "CCO":
            oxygen = next(i for i, atom in enumerate(molecule.atoms) if atom.atomic_number == 8)
            assert charges[oxygen] < -0.1, charges

    # Exercise OpenFF's separate direct invocation of sqm and its bond-order parser.
    benzene = Molecule.from_smiles("c1ccccc1", toolkit_registry=rdkit)
    benzene.generate_conformers(n_conformers=1, toolkit_registry=rdkit)
    assert benzene.n_conformers == 1
    print("AM1-Wiberg: benzene", flush=True)
    benzene.assign_fractional_bond_orders(
        bond_order_model="am1-wiberg",
        toolkit_registry=amber,
        use_conformers=benzene.conformers,
    )
    orders = np.array([bond.fractional_bond_order for bond in benzene.bonds], dtype=float)
    print(f"  bond orders: {orders}", flush=True)
    assert orders.shape == (benzene.n_bonds,), orders
    assert np.isfinite(orders).all() and (orders > 0).all(), orders
    aromatic = np.array([bond.is_aromatic for bond in benzene.bonds], dtype=bool)
    assert aromatic.sum() == 6, aromatic
    # Loose, architecture-independent sanity bounds for aromatic C-C and C-H bonds.
    assert ((orders[aromatic] > 1.1) & (orders[aromatic] < 1.9)).all(), orders
    assert ((orders[~aromatic] > 0.5) & (orders[~aromatic] < 1.2)).all(), orders
    print("OpenFF AmberTools integration checks passed", flush=True)


if __name__ == "__main__":
    main()
