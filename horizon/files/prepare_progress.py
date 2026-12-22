"""CryoxideMC: horizon-prepare keeps a cut-short preparation's progress (apply.sh change 14).

Horizon's preparer skips a step whose inputs and outputs are unchanged, judged against the
manifest (horizon-resources.json) a finished run writes. A run cut short (the client exporter
out of memory on a phone) wrote none, so the next one exported everything again. When the
server lane finishes, its manifest entries go to .cryoxide-progress.json in the resources;
the next run reads them over the manifest, and a finished run removes the file.

    python3 prepare_progress.py <horizon-prepare/src/lib.rs>

Copyright (C) 2026 Frost Studios. GNU LGPL v3 or later, as Horizon.
"""
import sys

path = sys.argv[1]
s = open(path).read()
if "const PROGRESS: &str" in s:
    sys.exit(0)

EDITS = [
    (
        "previous run's manifest",
        """    let previous = if manifest_path.exists() {
        read_json(&manifest_path)?
    } else {
        Value::Object(Vec::new())
    };""",
        """    let mut previous = if manifest_path.exists() {
        read_json(&manifest_path)?
    } else {
        Value::Object(Vec::new())
    };
    // CryoxideMC: a preparation cut short (out of memory on a phone) left the record of the
    // lanes it finished: their steps are skipped like a finished run's, by the same checks.
    if let Ok(Value::Object(saved)) = read_json(&resources.join(PROGRESS)) {
        if let Value::Object(entries) = &mut previous {
            for (key, value) in saved {
                entries.retain(|(k, _)| *k != key);
                entries.push((key, value));
            }
        }
    }""",
    ),
    (
        "server lane's end",
        """        run.close_worker(0);
        Ok(vec![
            ("gameplay_exporters_sha256", gameplay),
            ("entity_types_exporters_sha256", entity_types),
            ("behaviour_exporters_sha256", behaviour),
            ("datafix_exporters_sha256", datafix),
        ])
    });""",
        """        run.close_worker(0);
        let lane: Entries = vec![
            ("gameplay_exporters_sha256", gameplay),
            ("entity_types_exporters_sha256", entity_types),
            ("behaviour_exporters_sha256", behaviour),
            ("datafix_exporters_sha256", datafix),
        ];
        // CryoxideMC: what the manifest will say about this lane's steps, kept now, so a later
        // lane failing doesn't make the next run export them all again.
        let hashes = |names: &[&str]| -> Result<Value, String> {
            Ok(Value::Object(
                names.iter().map(|n| Ok((n.to_string(), run.file_hash(n)?))).collect::<Result<_, String>>()?,
            ))
        };
        let mut saved: Vec<(String, Value)> = run.origin.as_object().unwrap().to_vec();
        saved.extend([
            ("facts_sha256".to_string(), run.file_hash("facts.json")?),
            ("block_tags_sha256".to_string(), run.file_hash("block-tags.json")?),
            ("motion_exporters_sha256".to_string(), motion_sources.clone()),
            ("motion_files_sha256".to_string(), hashes(&motion_files)?),
            ("health_exporters_sha256".to_string(), health_sources.clone()),
            ("health_files_sha256".to_string(), hashes(&health_files)?),
            ("collision_exporters_sha256".to_string(), collision_sources.clone()),
            ("collision_sha256".to_string(), run.file_hash("cached-collision.nbt")?),
            ("render_exporters_sha256".to_string(), render_sources.clone()),
            ("render_files_sha256".to_string(), hashes(&render_files)?),
        ]);
        saved.extend(lane.iter().map(|(k, v)| (k.to_string(), v.clone())));
        write_json(&run.resources.join(PROGRESS), &Value::Object(saved))?;
        Ok(lane)
    });""",
    ),
    (
        "finished run",
        """            steps(&run, &lock, &oracle, minecraft)?;
            check::write_stamp(&resources)?;""",
        """            steps(&run, &lock, &oracle, minecraft)?;
            let _ = fs::remove_file(resources.join(PROGRESS));
            check::write_stamp(&resources)?;""",
    ),
    (
        "lane entries type",
        """/// The manifest entries a lane works out, by key.
type Entries""",
        """/// CryoxideMC: the lanes a preparation cut short had finished, as manifest entries.
const PROGRESS: &str = ".cryoxide-progress.json";

/// The manifest entries a lane works out, by key.
type Entries""",
    ),
]
for what, old, new in EDITS:
    if s.count(old) != 1:
        sys.exit(f"apply.sh: horizon-prepare's {what} has changed")
    s = s.replace(old, new)
open(path, "w").write(s)
