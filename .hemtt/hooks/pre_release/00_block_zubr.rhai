// addons/zubr contains the Zubr-class LCAC lifted out of CUP Vehicles. CUP-L 1.0
// forbids sharing modified CUP content without written permission, and explicitly
// forbids uploading it to Steam Workshop or any file-sharing service. RTZ ships to
// both, so a release must never carry that addon.
//
// This hook only keeps it out of releases: the addon IS tracked in git. If CUP ever
// grants written permission, delete this file. To cut a release before then, remove
// addons/zubr from the project and build again. Rename the addon and this path has to
// follow: it was once csat, and the check passed silently after the rename.
if HEMTT_RFS.join("addons").join("zubr").exists() {
    print("addons/zubr is present - it holds CUP content that must not be redistributed.");
    print("Remove addons/zubr before cutting a release. See addons/zubr/README.md.");
    throw "refusing to release with addons/zubr present (CUP-L 1.0)";
}
