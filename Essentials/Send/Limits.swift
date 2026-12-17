import Foundation

/// Úschovna's limits for a free package, as its price list stated them on 2026-10-04. From
/// quickUschovna (`Model/Package.swift`).
nonisolated enum Limits {
    /// "Free packages are limited to 30 GB." A drop over this is refused before anything uploads.
    static let freePackageBytes: Int64 = 30_000_000_000
    /// How long Úschovna keeps a free package, and so how long its link stays in Recent. Compressed
    /// files stay in Recent as long, by the design ("Links and files you make stay here for 14
    /// days.").
    static let retentionDays = 14
}
