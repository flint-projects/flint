# MessageDigest probe

Both fixtures digest the same input bytes with MD5 and write the complete digest.
The baseline calls OpenSSL's one-shot EVP interface. The candidate calls the Java
facade over the same pinned provider. The comparison measures the additional
Flint API and streaming context code. A no-provider C baseline and absolute
provider footprint are recorded separately by the local provider probe.
