// Per-dataset input tables for the plot template: the listed chains' rows of the
// PDB-wide tables of the data release (bin/extract_dataset.py, Python standard library).
process EXTRACT_DATASET {
    tag "$name"
    container params.python_container

    input:
    tuple val(name), path(list, stageAs: 'input/*')
    path data, stageAs: 'data/*'
    path extractor

    output:
    tuple val(name), path("${name}_*.csv"), path("${name}_redundant_stats.counts"), emit: tables
    path "${name}_extract.log", emit: log

    script:
    """
    python3 ${extractor} ${name} ${list} data 2> ${name}_extract.log \\
        || { cat ${name}_extract.log >&2; exit 1; }
    cat ${name}_extract.log >&2
    """
}

// Summary plots (PDF) and statistics (summary CSVs) of one dataset with the plot
// template (copy of datasets/0_scripts/plot_improved.R_template), base R only.
process PLOT_DATASET {
    tag "$name"
    container params.r_container

    input:
    tuple val(name), path(tables), path(counts)
    path release
    path template

    output:
    tuple val(name), path("${name}.pdf"), path("${name}_summary_*.csv"), path(tables), path(counts),
          path("${name}_plot.Rout"), path(release), emit: results

    script:
    // dataset names are restricted to [A-Za-z0-9_.-] in main.nf, safe for sed
    """
    sed "s/DATASET/${name}/g" ${template} > plot.R
    Rscript --no-restore --no-save plot.R > ${name}_plot.Rout 2>&1 \\
        || { cat ${name}_plot.Rout >&2; exit 1; }
    """
}
