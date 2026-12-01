module cfb

import rand

fn rnd(n int) []u8 {
	mut b := []u8{cap: n}
	for _ in 0 .. n {
		b << u8(rand.intn(256) or { 0 })
	}
	return b
}

fn test_roundtrip_mixed_streams_and_storages() {
	small := rnd(10)
	medium := rnd(4000) // still below the mini-stream cutoff
	boundary := rnd(4096)
	big := rnd(100_000)
	empty := []u8{}
	data := write([
		stream('EncryptionInfo', small),
		stream('EncryptedPackage', big),
		storage('\x06DataSpaces', [
			stream('Version', medium),
			storage('DataSpaceInfo', [stream('StrongEncryptionDataSpace', rnd(64))]),
			stream('Empty', empty),
		]),
		stream('Edge', boundary),
	])
	assert is_cfb(data)
	assert data.len % 512 == 0
	f := read(data)!
	assert f.stream('EncryptionInfo')? == small
	assert f.stream('EncryptedPackage')? == big
	assert f.stream('\x06DataSpaces/Version')? == medium
	assert f.stream('Edge')? == boundary
	assert f.stream('\x06DataSpaces/Empty')?.len == 0
	assert (f.stream('\x06DataSpaces/DataSpaceInfo/StrongEncryptionDataSpace')?).len == 64
	assert f.stream('missing') == none
}

fn test_many_children_make_a_valid_tree() {
	mut nodes := []Node{}
	for i in 0 .. 37 {
		nodes << stream('stream_${i}', rnd(i * 7 + 1))
	}
	data := write(nodes)
	f := read(data)!
	assert f.streams.len == 37
	for i in 0 .. 37 {
		assert (f.stream('stream_${i}')?).len == i * 7 + 1
	}
}

// 8 MB needs more FAT sectors than the 109 slots of the header, i.e. DIFAT sectors.
fn test_difat_for_large_streams() {
	big := rnd(8_000_000)
	data := write([stream('EncryptedPackage', big), stream('Info', rnd(100))])
	f := read(data)!
	assert f.stream('EncryptedPackage')? == big
}

fn test_rejects_garbage() {
	read('not a compound file at all, just some text that is long enough to pass length checks.....'.bytes()) or {
		assert true
		return
	}
	assert false
}
