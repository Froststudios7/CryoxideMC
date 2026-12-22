//! Automated Modrinth 1M+ Shader Pack -> iOS Metal MSL Compatibility Harness.
//!
//! Fetches every shader pack on Modrinth with >= 1,000,000 downloads, opens each `.zip`
//! through `horizon_shaders::pack::Pack`, discovers all programs, preprocesses & translates
//! every stage via `horizon_shaders`, validates with `naga`, and compiles to Metal Shading
//! Language (MSL) targeting iOS.
//!
//! Usage:
//!   cargo run --release --manifest-path tools/shader-compat-harness/Cargo.toml -- [--cache-dir dir] [--limit N]

use std::fs;
use std::path::{Path, PathBuf};
use serde::{Deserialize, Serialize};

const MODRINTH_SEARCH: &str =
    "https://api.modrinth.com/v2/search?facets=%5B%5B%22project_type:shader%22%5D%5D&index=downloads&limit=60";

#[derive(Deserialize)]
struct SearchResponse {
    hits: Vec<SearchHit>,
}

#[derive(Deserialize)]
struct SearchHit {
    project_id: String,
    slug: String,
    title: String,
    downloads: u64,
}

#[derive(Deserialize)]
struct VersionEntry {
    files: Vec<VersionFile>,
}

#[derive(Deserialize)]
struct VersionFile {
    url: String,
    filename: String,
    primary: bool,
}

#[derive(Serialize)]
struct PackReport {
    title: String,
    slug: String,
    downloads: u64,
    zip_filename: String,
    programs_found: usize,
    stages_ok: usize,
    stages_failed: usize,
    first_errors: Vec<String>,
}

fn fetch_1m_packs() -> Result<Vec<SearchHit>, String> {
    let resp: SearchResponse = ureq::get(MODRINTH_SEARCH)
        .set("User-Agent", "CryoxideMC-ShaderHarness/1.0 (froststudios.org)")
        .call()
        .map_err(|e| format!("Modrinth search failed: {e}"))?
        .into_json()
        .map_err(|e| format!("Modrinth JSON decode failed: {e}"))?;
    Ok(resp.hits.into_iter().filter(|h| h.downloads >= 1_000_000).collect())
}

fn download_pack(hit: &SearchHit, cache_dir: &Path) -> Result<PathBuf, String> {
    let ver_url = format!("https://api.modrinth.com/v2/project/{}/version", hit.project_id);
    let versions: Vec<VersionEntry> = ureq::get(&ver_url)
        .set("User-Agent", "CryoxideMC-ShaderHarness/1.0 (froststudios.org)")
        .call()
        .map_err(|e| format!("version fetch failed: {e}"))?
        .into_json()
        .map_err(|e| format!("version JSON failed: {e}"))?;

    let file = versions
        .iter()
        .flat_map(|v| v.files.iter())
        .find(|f| f.primary && f.filename.ends_with(".zip"))
        .or_else(|| {
            versions
                .iter()
                .flat_map(|v| v.files.iter())
                .find(|f| f.filename.ends_with(".zip"))
        })
        .ok_or_else(|| "no .zip file found on Modrinth".to_string())?;

    let dst = cache_dir.join(&file.filename);
    if dst.exists() {
        return Ok(dst);
    }
    let mut reader = ureq::get(&file.url)
        .set("User-Agent", "CryoxideMC-ShaderHarness/1.0 (froststudios.org)")
        .call()
        .map_err(|e| format!("download failed: {e}"))?
        .into_reader();
    let mut bytes = Vec::new();
    std::io::Read::read_to_end(&mut reader, &mut bytes)
        .map_err(|e| format!("read zip failed: {e}"))?;
    fs::write(&dst, &bytes).map_err(|e| format!("write zip failed: {e}"))?;
    Ok(dst)
}

fn validate_pack(hit: &SearchHit, zip_path: &Path) -> PackReport {
    let filename = zip_path
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();

    let mut report = PackReport {
        title: hit.title.clone(),
        slug: hit.slug.clone(),
        downloads: hit.downloads,
        zip_filename: filename,
        programs_found: 0,
        stages_ok: 0,
        stages_failed: 0,
        first_errors: Vec::new(),
    };

    let pack = match horizon_shaders::pack::Pack::open(zip_path) {
        Ok(p) => p,
        Err(e) => {
            report.stages_failed = 1;
            report.first_errors.push(format!("Pack::open failed: {e}"));
            return report;
        }
    };

    let discovered = horizon_shaders::discover::discover(&pack);
    report.programs_found = discovered.programs.len();

    let mut msl_opts = naga::back::msl::Options::default();
    msl_opts.lang_version = (3, 0);

    for prog in &discovered.programs {
        match horizon_shaders::compile_program_for_validation(&pack, prog) {
            Ok(modules) => {
                for (stage_name, module) in modules {
                    let mut validator = naga::valid::Validator::new(
                        naga::valid::ValidationFlags::all(),
                        naga::valid::Capabilities::all(),
                    );
                    match validator.validate(&module) {
                        Ok(info) => {
                            let pipe = naga::back::msl::PipelineOptions::default();
                            match naga::back::msl::write_string(&module, &info, &msl_opts, &pipe) {
                                Ok(_) => report.stages_ok += 1,
                                Err(e) => {
                                    report.stages_failed += 1;
                                    if report.first_errors.len() < 5 {
                                        report.first_errors.push(format!("{stage_name} MSL: {e}"));
                                    }
                                }
                            }
                        }
                        Err(e) => {
                            report.stages_failed += 1;
                            if report.first_errors.len() < 5 {
                                report.first_errors.push(format!("{stage_name} naga validate: {e}"));
                            }
                        }
                    }
                }
            }
            Err(e) => {
                report.stages_failed += 1;
                if report.first_errors.len() < 5 {
                    report.first_errors.push(format!("translate: {e}"));
                }
            }
        }
    }

    report
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let cache_dir = PathBuf::from(
        args.windows(2)
            .find(|w| w[0] == "--cache-dir")
            .map(|w| w[1].as_str())
            .unwrap_or("target/modrinth-1m-cache"),
    );
    let limit: usize = args
        .windows(2)
        .find(|w| w[0] == "--limit")
        .and_then(|w| w[1].parse().ok())
        .unwrap_or(100);

    fs::create_dir_all(&cache_dir).expect("create cache dir");
    let packs = fetch_1m_packs().expect("fetch Modrinth 1M+ shaders");
    println!("Found {} Modrinth shader packs with >= 1M downloads", packs.len());

    let mut reports = Vec::new();
    for hit in packs.into_iter().take(limit) {
        print!("Testing {} ({:.2}M)... ", hit.title, hit.downloads as f64 / 1e6);
        match download_pack(&hit, &cache_dir) {
            Ok(zip_path) => {
                let rep = validate_pack(&hit, &zip_path);
                println!("{} ok / {} failed", rep.stages_ok, rep.stages_failed);
                reports.push(rep);
            }
            Err(e) => {
                println!("DOWNLOAD ERROR: {e}");
                reports.push(PackReport {
                    title: hit.title,
                    slug: hit.slug,
                    downloads: hit.downloads,
                    zip_filename: String::new(),
                    programs_found: 0,
                    stages_ok: 0,
                    stages_failed: 1,
                    first_errors: vec![e],
                });
            }
        }
    }

    let json = serde_json::to_string_pretty(&reports).expect("serialize report");
    let out_path = cache_dir.join("shader-compat-report.json");
    fs::write(&out_path, &json).expect("write report");
    let passed = reports.iter().filter(|r| r.stages_failed == 0 && r.stages_ok > 0).count();
    println!("\nSummary: {passed}/{} packs passed 100% MSL validation -> {}", reports.len(), out_path.display());
}
