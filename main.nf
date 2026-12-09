#!/usr/bin/env nextflow

include { EXTRACT_DATASET; PLOT_DATASET } from './modules/dataset_report'

// Files of a data release used by the report (written weekly by workflow/update on datmos).
def dataFiles() {
    return ['RELEASE', 'pdbid_chain_type_methods.csv.gz', 'eligible_chains.csv.gz', 'ucqs.csv.gz',
            'ntc_stats.csv.gz', 'pairs_stats.csv.gz', 'partners.csv.gz', 'valence_stats.csv.gz',
            'clusters_RNA.csv.gz', 'clusters_DNA.csv.gz']
}

// Is a Docker image already present locally (so it won't need pulling)?
def imageAvailable(String image) {
    try {
        def p = ["docker", "image", "inspect", image].execute()
        p.consumeProcessOutput()
        p.waitFor()
        return p.exitValue() == 0
    }
    catch (IOException _e) {
        return false
    }
}

def ensureDocker(boolean offline) {
    // Without Docker (-profile local) the processes need python3 and Rscript on the PATH.
    if (!workflow.containerEngine) {
        return
    }
    def ok = false
    try {
        def proc = ["docker", "info"].execute()
        proc.consumeProcessOutput()   // drain stdout/stderr so the process can't block
        proc.waitFor()
        ok = (proc.exitValue() == 0)
    }
    catch (IOException _e) {
        ok = false                    // docker binary not on PATH
    }
    if (!ok) {
        error """
        ERROR: Docker is not available.

        This pipeline runs its steps in the '${params.python_container}' and '${params.r_container}'
        Docker containers, so a working Docker installation with a running daemon is required.
        Verify with:  docker info

        Alternatively run without containers (python3 and Rscript on the PATH):  -profile local
        """.stripIndent()
    }
    if (offline) {
        def missing = [params.python_container, params.r_container].findAll { img -> !imageAvailable(img) }
        if (missing) {
            error """
            ERROR: Docker image(s) ${missing.join(', ')} not available locally and --offline is set.

            Pull them once while online ('docker pull <image>'), or re-run without --offline.
            """.stripIndent()
        }
    }
}

// "release: 2026-12-06" line of a RELEASE file
def releaseDate(String text) {
    def m = text =~ /(?m)^release:\s*(\S+)/
    return m.find() ? m.group(1) : null
}

// URL of the data release (params.data_url, default .../releases/latest), no trailing slash
def dataUrl() {
    return params.data_url.toString().replaceAll('/+$', '')
}

// RELEASE file of the data release on the server. Best-effort: null on any failure
// (offline, DNS, server down, ...) so the check never breaks a run with cached data.
def fetchRelease() {
    def url = "${dataUrl()}/RELEASE"
    try {
        def conn = new URL(url).openConnection()
        conn.setRequestProperty("User-Agent", "datanaut-nf")
        conn.connectTimeout = 10000
        conn.readTimeout = 10000
        return conn.inputStream.text
    }
    catch (Exception _e) {
        return null
    }
}

// Make sure the data release of params.data_url is in params.data_dir and return that directory.
// It is downloaded when nothing is cached, when the server's release differs from the cached
// one (with the default .../latest: after each weekly update), or with --updateData. RELEASE is
// read again after the download and must be unchanged, so a run never mixes two releases if
// 'latest' moves during the download. --offline uses the cached copy only.
def ensureData(boolean offline, boolean force) {
    def dir      = new File(params.data_dir.toString()).absoluteFile
    def relFile  = new File(dir, 'RELEASE')
    def files    = dataFiles()
    def complete = files.every { f -> new File(dir, f).exists() }
    def local    = complete ? releaseDate(relFile.text) : null

    if (offline) {
        if (!complete) {
            error """
            ERROR: no complete data release in ${dir} and --offline is set, so it cannot be downloaded.

            Re-run without --offline to fetch it from ${params.data_url}.
            """.stripIndent()
        }
        if (force) log.warn "--updateData ignored because --offline is set."
        log.info "Using the cached data release ${local} (--offline)."
        return dir
    }

    // URL the cached release was downloaded from (data_dir/SOURCE)
    def srcFile    = new File(dir, 'SOURCE')
    def source     = srcFile.exists() ? srcFile.text.trim() : null
    def remoteText = fetchRelease()
    def remote     = remoteText ? releaseDate(remoteText) : null
    if (!remote) {
        // server unreachable: the cache stands in only for the same URL (e.g. latest while the
        // server is down), never for a different release that was asked for
        if (complete && source == dataUrl()) {
            log.warn "Could not check ${dataUrl()} for a newer data release; using the cached release ${local}."
            return dir
        }
        error "ERROR: could not read ${dataUrl()}/RELEASE" +
              (complete ? " (the cached release ${local} in ${dir} is from ${source ?: 'an unknown URL'})."
                        : " and no data release is cached in ${dir}.")
    }
    if (complete && remote == local && !force) {
        srcFile.text = dataUrl() + '\n'
        log.info "Data release ${local} (up to date)."
        return dir
    }

    log.info(complete ? (force ? "Re-downloading data release ${remote} (--updateData) ..."
                               : "Updating the data release ${local} -> ${remote} ...")
                      : "Downloading data release ${remote} to ${dir} ...")
    def base = dataUrl()
    dir.parentFile.mkdirs()
    // RELEASE is the first file downloaded and is fetched again at the end: both must name
    // the release read above, otherwise the release changed during the download
    def cmd = """
        set -euo pipefail
        TMP=\$(mktemp -d "${dir.parent}/.download.XXXXXX")
        trap 'rm -rf "\$TMP"' EXIT
        for f in ${files.join(' ')}; do
            curl -fsSL --retry 3 -o "\$TMP/\$f" "${base}/\$f"
            case "\$f" in *.gz) gzip -t "\$TMP/\$f" ;; esac
        done
        curl -fsSL --retry 3 -o "\$TMP/RELEASE.end" "${base}/RELEASE"
        grep -q "^release: ${remote}\$" "\$TMP/RELEASE" && cmp -s "\$TMP/RELEASE" "\$TMP/RELEASE.end" \\
            || { echo "the data release at ${base} changed during the download; run again" >&2; exit 1; }
        mkdir -p "${dir}"
        for f in ${files.join(' ')}; do mv -f "\$TMP/\$f" "${dir}/\$f"; done
        echo "${base}" > "${dir}/SOURCE"
    """.stripIndent()
    def proc = ["bash", "-c", cmd].execute()
    proc.consumeProcessOutputStream(System.out)
    proc.consumeProcessErrorStream(System.err)
    proc.waitFor()
    if (proc.exitValue() != 0) {
        error "ERROR: download of data release ${remote} from ${base} failed" +
              (complete ? " (the cached release ${local} in ${dir} is unchanged)." : ".")
    }
    log.info "Data release ${remote} installed in ${dir}."
    return dir
}

workflow {
    main:
    def offline = (params.offline == true || params.offline == 'true')
    def force   = (params.updateData == true || params.updateData == 'true')

    if (!params.input) {
        error """
        ERROR: --input is required

        Usage:
          nextflow run main.nf --input my_set_pdbid_chain.csv
          nextflow run main.nf --input 'lists/*_pdbid_chain.csv' --outdir results

        Input: one chain per line, "pdbid chain" (auth chain ID), whitespace or comma separated.
        Each list is one dataset, named after its file (without _pdbid_chain.csv / extension).
        """.stripIndent()
    }

    ensureDocker(offline)
    def dataDir = ensureData(offline, force)

    def lists = channel
        .fromPath(params.input, checkIfExists: true)
        .map { f ->
            def name = f.name.replaceAll(/_pdbid_chain\.csv$/, '').replaceAll(/\.(csv|txt|tsv|list)$/, '')
            if (!(name ==~ /[A-Za-z0-9_.\-]+/)) {
                error "Dataset name '${name}' (from ${f.name}) may only contain letters, digits, '_', '.', '-'"
            }
            tuple(name, f)
        }
    def data = channel.value(dataFiles().findAll { f -> f.endsWith('.gz') }.collect { f -> file("${dataDir}/${f}") })
    def release = channel.value(file("${dataDir}/RELEASE"))

    EXTRACT_DATASET(lists, data, file("${projectDir}/bin/extract_dataset.py"))
    PLOT_DATASET(EXTRACT_DATASET.out.tables, release, file("${projectDir}/bin/plot_dataset.R_template"))

    publish:
    results = PLOT_DATASET.out.results
}

output {
    results {
        path { name, _pdf, _summaries, _tables, _counts, _rout, _release -> name }
        mode 'copy'
    }
}
