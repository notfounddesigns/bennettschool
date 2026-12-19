import Foundation

/// Connection settings for the live Supabase project. These mirror
/// `src/lib/supabase.ts` in the web app — change them in both places together.
enum Config {
    static let supabaseURL = URL(string: "https://wivquwyesxwcysjgtuji.supabase.co")!
    static let supabaseKey = "sb_publishable_inqQrSuwsDxQ3WnPPlxHRA_Lz9UDtA1"
    static let punchPhotosBucket = "punch-photos"
    static let managerRoleID = 3
    static let pinLength = 6
}
