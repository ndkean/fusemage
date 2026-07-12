package layout

INITIAL_HASH_SEED: u64 : 14695981039346656037
hash_code_bytes :: proc(input: []byte) -> u64 {
    h := INITIAL_HASH_SEED
    p := input
    n := len(input)
    for _ in 0..<n {
        h = (h ~ u64(p[0])) * 0x100000001b3
        p = p[1:]
    }
    return u64(h)
}

hash_code_string :: proc(input: string) -> u64 {
    return hash_code_bytes(transmute([]byte)input)
}

hash_code :: proc {
hash_code_bytes,
hash_code_string,
}
