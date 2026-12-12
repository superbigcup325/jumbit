///|
/// Atomic write: create a tmp file in the same directory (tmp_ + 16 random characters, retried 5 times on collision)
/// -> write -> sync -> rename for an atomic replacement; on failure errdefer cleans up the tmp and rethrows as is.
/// (matching upstream src/util.rs util::write; rename is atomic on UNIX)
pub async fn write_atomic(path : String, contents : Bytes) -> Unit {
  let basename = @path.Path(path).basename()
  let dir = path[:basename.start_offset()].to_owned()
  let pair = for attempts = 0 {
    let tmp = dir + "tmp_" + rand_name()
    let opened = @afs.create(tmp, allow_existing=false) catch {
      @os_error.OsError(AlreadyExists, ..) if attempts < 4 =>
        continue attempts + 1
      e => raise e
    }
    break (opened, tmp)
  }
  let (file, tmp) = pair
  errdefer (@afs.remove(tmp, allow_missing=true) catch { _ => () })
  {
    defer file.close()
    file.write(contents)
    file.sync()
  }
  @afs.rename(tmp, path, replace=true)
}

///|
/// A process-level random source ([#11]): the global singleton advances the ChaCha8 sequence on every call, so tmp names are
/// unique within the process. Since moonc v0.10.15 a no-argument Rand() seeds from platform entropy (falling back to a fixed
/// built-in seed only when entropy is unavailable), so sequences differ across processes too; before that a no-argument Rand::new() used a fixed seed and a fresh one per call inside the function
/// produced the same sequence, so write_atomic\'s 5 retries kept colliding on one tmp name
let global_rand : @random.Rand = @random.Rand()

///|
/// The random tmp name: advanced from the process-level generator, 16 lowercase alphanumerics
fn rand_name() -> String {
  let alphabet = "abcdefghijklmnopqrstuvwxyz0123456789".to_array()
  let sb = StringBuilder()
  for _ in 0..<16 {
    sb.write_char(alphabet[global_rand.int(limit=36)])
  }
  sb.to_string()
}
