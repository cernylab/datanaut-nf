<h1><img src="assets/datanaut-nf_logo.png" alt="datanaut-nf" width="720"></h1>

Data and summary plots for lists of RNA/DNA chains from the PDB.

`datanaut-nf` is the Nextflow pipeline of DataNAut, a service of datmos (DATabase of MOlecular
Structures). It takes one or more lists of PDB chains and produces, for each list, the per-chain
data, summary statistics and a PDF of summary plots:
- DNATCO NtC assignment and confal;
- base pairing;
- valence geometry;
- X-ray/cryo-EM validation;
- UCQS (unified chain quality score);
- sequence redundancy;
- experimental methods;
- list checks: chains not suitable for a reference set, and base-pairing partners missing
  from the list.

The data come from https://datanaut.datmos.org/releases/, a PDB-wide data release updated every
week after the PDB release. Only the tables the reports need are downloaded (about 50 MB),
once, and refreshed when a new release appears.

## Quick start

Requirements: [Nextflow](https://www.nextflow.io/) >= 24 and Docker (or see
[Running without Docker](#running-without-docker)).

    nextflow run cernylab/datanaut-nf --input my_set_pdbid_chain.csv
    nextflow run cernylab/datanaut-nf --input 'lists/*_pdbid_chain.csv' --outdir results

Each list file is one dataset; the results are in `<outdir>/<dataset>/`.

## Input

A text file with one chain per line, `pdbid chain`, separated by whitespace or a comma:

    pdbid,chain
    1ehz,A
    1fjg A
    pdb_00004tna,A

- `pdbid`: classic (`1ehz`) or extended (`pdb_00008a3d`, `00008a3d`) PDB ID;
- `chain`: the author chain ID (`auth_asym_id`);
- empty lines, lines starting with `#` and a `pdbid ...` header line are skipped;
- duplicate lines are counted once, malformed lines are skipped (both with a warning in the
  task log); chains not found in the data release are counted on the list-checks page.

The dataset name is the file name without `_pdbid_chain.csv` (or without `.csv`, `.txt`,
`.tsv`, `.list`); it may contain letters, digits, `_`, `.` and `-`.

## Output

`<outdir>/<dataset>/`:

| File | Content |
|---|---|
| `<dataset>.pdf` | summary plots: title page, list checks, then one page per data type |
| `<dataset>_chains.csv` | one row per listed chain: found in the data release, NA type (RNA/DNA), method, eligibility and reason, data found (NtC, pairs, valence), UCQS, sequence group and number of its members in the list, pairing class, partner chains and those not in the list |
| `<dataset>_list_summary.csv` | counts and percentages of the above |
| `<dataset>_summary_*.csv` | summary statistics of the plotted values (n, quantiles, mean, mode, ...); one file each for `ntc`, `pairs`, `valence`, `validation`, `ucqs`, `redundancy`, `redundancy_freq`, `methods` |
| `<dataset>_*_stats.csv` | the rows of the PDB-wide tables for the listed chains; one file each for `NtC`, `pairs`, `valence`, `validation`, `methods`, `UCQS` |
| `<dataset>_redundant_stats.counts` | number of listed chains in each sequence group |
| `<dataset>_plot.Rout` | log of the plotting step |
| `RELEASE` | the data release used (date, numbers of PDB RNA/DNA chains) |

### What the values mean

- **NtC and confal**: dinucleotide conformer classes and their confidence assigned by
  [DNATCO](https://dnatco.datmos.org/) v5.0.
- **Base pairs**: from the DNATCO extended mmCIF files. Pairing classes of a chain:
  `within_chain_only`, `with_other_chains_only`, `both`, `unpaired`. Partners not in the list
  are chains the listed chain pairs with that the list does not contain (e.g. the other strand of
  a duplex).
- **Valence geometry**: bond lengths and angles classified by DNATCO (common, rare, ...).
- **Validation**: from the wwPDB validation reports; mean RSCC per chain for X-ray structures,
  mean Q-score for cryo-EM structures, resolution and the fraction of unobserved residues.
- **UCQS**: a score per chain combining resolution and the validation metrics, with separate
  weights for RNA/DNA and X-ray/cryo-EM (lower is better).
- **Sequence redundancy**: chains are grouped into 90% sequence-identity neighborhoods (RNA
  and DNA separately); a chain belongs to its lowest-numbered group. The plots show how many
  listed chains share a group.
- **Eligibility**: whether a chain is suitable for a reference set; if not, why:
  `not_in_current_PDB` (obsolete), `L_enantiomer_majority` (mirror-image nucleic acid),
  `no_nucleotide_monomer`, `P_trace` (phosphorus-only model), `abasic`, `short_reference`,
  `excluded_entry`.

## Data release

`--data_url` (default `https://datanaut.datmos.org/releases/latest`) is the release to use.
`releases/` holds the dated weekly releases (`releases/<YYYY-MM-DD>/`) and `latest`, which
points to the newest. A dated URL repeats an analysis on an older release, as long as it is
kept on the server (about one year).

A release is built every Thursday afternoon (CET) from:
- the weekly PDB release (mmCIF files and wwPDB validation reports);
- the DNATCO assignments of the new and modified entries;
- RCSB metadata (sequences, entity types, methods, dates).

The pipeline downloads these files of the release into `--data_dir`:
`RELEASE`, `pdbid_chain_type_methods.csv.gz`, `eligible_chains.csv.gz`, `ucqs.csv.gz`,
`ntc_stats.csv.gz`, `pairs_stats.csv.gz`, `partners.csv.gz`, `valence_stats.csv.gz`,
`clusters_RNA.csv.gz`, `clusters_DNA.csv.gz`.

The release also contains the RCSB metadata (`rcsb_NA_graphQL.json.gz`), the lists of all PDB
RNA, DNA and hybrid chains (`PDB_{RNA,DNA,hybrid}_pdbid_chain.csv`), and the entries changed
or made obsolete since the previous release (`changed.txt`, `obsolete.txt`).

### The local copy

- The first run downloads the release. Later runs compare `<data_url>/RELEASE` with the
  cached copy and download again only when the release changed (with `latest`: after each
  weekly update).
- The files are checked (`gzip -t`) and replace the cached copy only when all are complete.
  If `latest` moves to a new release during the download, the run stops and asks to run
  again.
- If the server can't be reached, the cached release is used with a warning, but only if it
  was downloaded from the same `--data_url`.
- `--updateData` downloads the release again; `--offline` uses the cached copy without any
  network access.

## Parameters

| Parameter | Default | Meaning |
|---|---|---|
| `--input` | (required) | chain list file(s); a quoted glob gives one dataset per file |
| `--outdir` | `results` | output directory |
| `--data_url` | `https://datanaut.datmos.org/releases/latest` | data release |
| `--data_dir` | `data/` in the pipeline directory | local copy of the data release |
| `--updateData` | `false` | download the data release again |
| `--offline` | `false` | no network: cached data release and local Docker images only |
| `--python_container` | `python:3.12-slim` | image of the extraction step |
| `--r_container` | `r-base:4.4.2` | image of the plotting step |

## Steps and containers

| Process | Container | What it does |
|---|---|---|
| `EXTRACT_DATASET` | `python:3.12-slim` | `bin/extract_dataset.py` (Python standard library): the listed chains' rows, list checks |
| `PLOT_DATASET` | `r-base:4.4.2` | `bin/plot_dataset.R_template` (base R, `cairo_pdf`): plots and summary statistics |

Both images are public and pulled on the first run. The output files are owned by the user
who runs the pipeline, with both rootful and rootless Docker.

### Running without Docker

    nextflow run cernylab/datanaut-nf -profile local --input my_set_pdbid_chain.csv

needs `python3` (>= 3.8) and `Rscript` (with cairo support) on the `PATH`.

## Citation

DataNAut and `datanaut-nf`: paper in preparation. NtC and valence data: DNATCO
(https://dnatco.datmos.org/).
