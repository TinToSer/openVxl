module openvxl

import os
import encoding.base64
import crypto.aes
import crypto.cipher
import crypto.hmac
import crypto.rand as crand
import crypto.sha1
import crypto.sha256
import crypto.sha512
import openvxl.cfb
import openvxl.xml

// Password protection per ECMA-376 / MS-OFFCRYPTO: an encrypted workbook is a
// compound file holding "EncryptionInfo" and "EncryptedPackage" streams.
//   * decrypt: agile (Office 2010+) and standard (Office 2007) encryption
//   * encrypt: agile, SHA-512 + AES-256-CBC with a 100000 round key derivation

const block_key_verifier_input = [u8(0xfe), 0xa7, 0xd2, 0x76, 0x3b, 0x4b, 0x9e, 0x79]
const block_key_verifier_value = [u8(0xd7), 0xaa, 0x0f, 0x6d, 0x30, 0x61, 0x34, 0x4e]
const block_key_encrypted_key = [u8(0x14), 0x6e, 0x0b, 0xe7, 0xab, 0xac, 0xd0, 0xd6]
const block_key_hmac_key = [u8(0x5f), 0xb2, 0xad, 0x01, 0x0c, 0xb9, 0xe1, 0xf6]
const block_key_hmac_value = [u8(0xa0), 0x67, 0x7f, 0x02, 0xb2, 0x2c, 0x84, 0x33]
const segment_size = 4096

fn package_size(package []u8) u64 {
	mut n := u64(0)
	for i in 0 .. 8 {
		n |= u64(package[i]) << u64(8 * i)
	}
	return n
}

fn is_cfb(data []u8) bool {
	return cfb.is_cfb(data)
}

fn utf16le(s string) []u8 {
	mut out := []u8{cap: s.len * 2}
	for r in s.runes() {
		c := int(r)
		if c >= 0x10000 {
			v := c - 0x10000
			hi := 0xd800 + (v >> 10)
			lo := 0xdc00 + (v & 0x3ff)
			out << u8(hi & 0xff)
			out << u8(hi >> 8)
			out << u8(lo & 0xff)
			out << u8(lo >> 8)
		} else {
			out << u8(c & 0xff)
			out << u8(c >> 8)
		}
	}
	return out
}

fn le32_bytes(v int) []u8 {
	return [u8(v & 0xff), u8((v >> 8) & 0xff), u8((v >> 16) & 0xff), u8((v >> 24) & 0xff)]
}

fn hash_by(name string, data []u8) ![]u8 {
	return match name.to_upper().replace('-', '') {
		'SHA1' { sha1.sum(data) }
		'SHA256' { sha256.sum256(data) }
		'SHA384' { sha512.sum384(data) }
		'SHA512' { sha512.sum512(data) }
		else { error('openvxl: unsupported hash algorithm ${name}') }
	}
}

fn aes_cbc(key []u8, iv []u8, src []u8, encrypt bool) ![]u8 {
	if src.len % 16 != 0 {
		return error('openvxl: encrypted data is not block aligned')
	}
	if key.len != 16 && key.len != 24 && key.len != 32 {
		return error('openvxl: invalid AES key length ${key.len}')
	}
	block := aes.new_cipher(key)
	mut cbc := cipher.new_cbc(block, iv)
	mut dst := []u8{len: src.len}
	if encrypt {
		cbc.encrypt_blocks(mut dst, src)
	} else {
		cbc.decrypt_blocks(mut dst, src)
	}
	return dst
}

fn aes_ecb_decrypt(key []u8, src []u8) ![]u8 {
	if src.len % 16 != 0 {
		return error('openvxl: encrypted data is not block aligned')
	}
	block := aes.new_cipher(key)
	mut out := []u8{len: src.len}
	mut i := 0
	for i < src.len {
		mut dst := []u8{len: 16}
		block.decrypt(mut dst, src[i..i + 16])
		for k in 0 .. 16 {
			out[i + k] = dst[k]
		}
		i += 16
	}
	return out
}

fn fit(b []u8, n int, pad u8) []u8 {
	if b.len == n {
		return b
	}
	if b.len > n {
		return b[..n].clone()
	}
	mut out := b.clone()
	for out.len < n {
		out << pad
	}
	return out
}

// ---------------------------------------------------------------- agile

struct AgileKeyData {
mut:
	salt_size          int
	block_size         int
	key_bits           int
	hash_size          int
	hash_alg           string
	salt               []u8
	spin_count         int
	enc_verifier_input []u8
	enc_verifier_value []u8
	enc_key_value      []u8
	enc_hmac_key       []u8
	enc_hmac_value     []u8
}

fn parse_agile(info []u8) !(AgileKeyData, AgileKeyData) {
	root := xml.parse(info[8..].bytestr())!
	kd_node := root.child('keyData') or { return error('openvxl: encryption info has no keyData') }
	mut kd := AgileKeyData{
		salt_size:  kd_node.attr('saltSize').int()
		block_size: kd_node.attr('blockSize').int()
		key_bits:   kd_node.attr('keyBits').int()
		hash_size:  kd_node.attr('hashSize').int()
		hash_alg:   kd_node.attr('hashAlgorithm')
		salt:       base64.decode(kd_node.attr('saltValue'))
	}
	if di := root.child('dataIntegrity') {
		kd.enc_hmac_key = base64.decode(di.attr('encryptedHmacKey'))
		kd.enc_hmac_value = base64.decode(di.attr('encryptedHmacValue'))
	}
	if kd_node.attr('cipherAlgorithm') != 'AES'
		|| kd_node.attr('cipherChaining') != 'ChainingModeCBC' {
		return error('openvxl: unsupported cipher (only AES-CBC is supported)')
	}
	encs := root.child('keyEncryptors') or {
		return error('openvxl: encryption info has no keyEncryptors')
	}
	ke := encs.child('keyEncryptor') or { return error('openvxl: no key encryptor') }
	ek := ke.child('encryptedKey') or {
		return error('openvxl: only password protected workbooks are supported')
	}
	mut pk := AgileKeyData{
		salt_size:          ek.attr('saltSize').int()
		block_size:         ek.attr('blockSize').int()
		key_bits:           ek.attr('keyBits').int()
		hash_size:          ek.attr('hashSize').int()
		hash_alg:           ek.attr('hashAlgorithm')
		salt:               base64.decode(ek.attr('saltValue'))
		spin_count:         ek.attr('spinCount').int()
		enc_verifier_input: base64.decode(ek.attr('encryptedVerifierHashInput'))
		enc_verifier_value: base64.decode(ek.attr('encryptedVerifierHashValue'))
		enc_key_value:      base64.decode(ek.attr('encryptedKeyValue'))
	}
	if pk.block_size != 16 || kd.block_size != 16 {
		return error('openvxl: unsupported cipher block size')
	}
	return kd, pk
}

// derive_key stretches the password into the intermediate hash.
fn password_hash(pk AgileKeyData, password string) ![]u8 {
	mut seed := pk.salt.clone()
	seed << utf16le(password)
	mut h := hash_by(pk.hash_alg, seed)!
	for i in 0 .. pk.spin_count {
		mut buf := le32_bytes(i)
		buf << h
		h = hash_by(pk.hash_alg, buf)!
	}
	return h
}

fn block_key(pk AgileKeyData, h []u8, block []u8) ![]u8 {
	mut buf := h.clone()
	buf << block
	hh := hash_by(pk.hash_alg, buf)!
	return fit(hh, pk.key_bits / 8, 0x36)
}

fn hmac_by(name string, key []u8, data []u8) ![]u8 {
	return match name.to_upper().replace('-', '') {
		'SHA1' { hmac.new(key, data, sha1.sum, sha1.block_size) }
		'SHA256' { hmac.new(key, data, sha256.sum256, sha256.block_size) }
		'SHA384' { hmac.new(key, data, sha512.sum384, sha512.block_size) }
		'SHA512' { hmac.new(key, data, sha512.sum512, sha512.block_size) }
		else { error('openvxl: unsupported HMAC algorithm ${name}') }
	}
}

fn agile_decrypt(info []u8, package []u8, password string) ![]u8 {
	kd, pk := parse_agile(info)!
	h := password_hash(pk, password)!
	iv := fit(pk.salt, pk.block_size, 0x36)
	vin := aes_cbc(block_key(pk, h, block_key_verifier_input)!, iv, pk.enc_verifier_input, false)!
	vval := aes_cbc(block_key(pk, h, block_key_verifier_value)!, iv, pk.enc_verifier_value, false)!
	check := hash_by(pk.hash_alg, vin[..pk.salt_size])!
	if vval.len < pk.hash_size || check[..pk.hash_size] != vval[..pk.hash_size] {
		return error('openvxl: incorrect password')
	}
	secret :=
		aes_cbc(block_key(pk, h, block_key_encrypted_key)!, iv, pk.enc_key_value, false)![..pk.key_bits / 8].clone()
	if package.len < 8 {
		return error('openvxl: encrypted package is truncated')
	}
	// Verify dataIntegrity HMAC when present (MS-OFFCRYPTO 2.3.4.14)
	if kd.enc_hmac_key.len > 0 && kd.enc_hmac_value.len > 0 && kd.hash_size > 0 {
		mut kbuf := kd.salt.clone()
		kbuf << block_key_hmac_key
		iv_key := fit(hash_by(kd.hash_alg, kbuf)!, 16, 0x36)
		mut vbuf := kd.salt.clone()
		vbuf << block_key_hmac_value
		iv_val := fit(hash_by(kd.hash_alg, vbuf)!, 16, 0x36)
		dec_hmac_key := aes_cbc(secret, iv_key, kd.enc_hmac_key, false)!
		dec_hmac_val := aes_cbc(secret, iv_val, kd.enc_hmac_value, false)!
		if dec_hmac_key.len >= kd.hash_size && dec_hmac_val.len >= kd.hash_size {
			computed := hmac_by(kd.hash_alg, dec_hmac_key[..kd.hash_size], package)!
			if computed.len < kd.hash_size || computed[..kd.hash_size] != dec_hmac_val[..kd.hash_size] {
				return error('openvxl: encrypted package integrity check (HMAC) failed')
			}
		}
	}
	size := package_size(package)
	data := package[8..]
	mut out := []u8{cap: data.len}
	mut seg := 0
	mut off := 0
	for off < data.len {
		end := if off + segment_size > data.len { data.len } else { off + segment_size }
		mut sbuf := kd.salt.clone()
		sbuf << le32_bytes(seg)
		siv := fit(hash_by(kd.hash_alg, sbuf)!, 16, 0x36)
		out << aes_cbc(secret, siv, data[off..end], false)!
		off = end
		seg++
	}
	if u64(out.len) > size {
		out = out[..int(size)].clone()
	}
	return out
}

// ---------------------------------------------------------------- standard (Office 2007)

fn standard_decrypt(info []u8, package []u8, password string) ![]u8 {
	if info.len < 12 {
		return error('openvxl: encryption info is truncated')
	}
	hdr_size := int(info[8]) + int(info[9]) * 256 + int(info[10]) * 65536
	if hdr_size < 20 || 12 + hdr_size + 72 > info.len {
		return error('openvxl: standard encryption header is truncated')
	}
	hdr := info[12..12 + hdr_size]
	key_size := int(hdr[16]) + int(hdr[17]) * 256
	alg_id := int(hdr[8]) + int(hdr[9]) * 256
	if alg_id !in [0x660e, 0x660f, 0x6610] {
		return error('openvxl: unsupported standard encryption algorithm (RC4)')
	}
	v := info[12 + hdr_size..]
	salt := v[4..20]
	enc_verifier := v[20..36]
	enc_hash := v[40..72]
	mut seed := salt.clone()
	seed << utf16le(password)
	mut h := sha1.sum(seed)
	for i in 0 .. 50000 {
		mut buf := le32_bytes(i)
		buf << h
		h = sha1.sum(buf)
	}
	mut hb := h.clone()
	hb << le32_bytes(0)
	hfinal := sha1.sum(hb)
	mut b1 := []u8{len: 64, init: 0x36}
	mut b2 := []u8{len: 64, init: 0x5c}
	for i in 0 .. 20 {
		b1[i] ^= hfinal[i]
		b2[i] ^= hfinal[i]
	}
	mut x := sha1.sum(b1)
	x << sha1.sum(b2)
	key := x[..key_size / 8].clone()
	verifier := aes_ecb_decrypt(key, enc_verifier)!
	vhash := aes_ecb_decrypt(key, enc_hash)!
	if sha1.sum(verifier)[..] != vhash[..20] {
		return error('openvxl: incorrect password')
	}
	if package.len < 8 {
		return error('openvxl: encrypted package is truncated')
	}
	size := package_size(package)
	mut out := aes_ecb_decrypt(key, package[8..])!
	if u64(out.len) > size {
		out = out[..int(size)].clone()
	}
	return out
}

// decrypt_package unwraps an encrypted workbook into the plain ZIP package.
fn decrypt_package(data []u8, password string) ![]u8 {
	f := cfb.read(data)!
	info := f.stream('EncryptionInfo') or {
		return error('openvxl: this compound file is not an encrypted OOXML package')
	}
	package := f.stream('EncryptedPackage') or {
		return error('openvxl: encrypted package stream is missing')
	}
	if info.len < 8 {
		return error('openvxl: encryption info is truncated')
	}
	major := int(info[0]) + int(info[1]) * 256
	minor := int(info[2]) + int(info[3]) * 256
	if major == 4 && minor == 4 {
		return agile_decrypt(info, package, password)
	}
	if major >= 2 && major <= 4 && minor == 2 {
		return standard_decrypt(info, package, password)
	}
	return error('openvxl: unsupported encryption version ${major}.${minor}')
}

// ---------------------------------------------------------------- agile encryption

fn random_bytes(n int) ![]u8 {
	return crand.read(n)!
}

fn b64(b []u8) string {
	return base64.encode(b)
}

// encrypt_package wraps a ZIP package in an agile-encrypted compound file.
fn encrypt_package(zip_data []u8, password string) ![]u8 {
	hash_alg := 'SHA512'
	key_bits := 256
	spin := 100000
	salt_key := random_bytes(16)!
	salt_data := random_bytes(16)!
	secret := random_bytes(key_bits / 8)!
	pk := AgileKeyData{
		salt:       salt_key
		hash_alg:   hash_alg
		spin_count: spin
		key_bits:   key_bits
	}
	h := password_hash(pk, password)!
	// verifier
	verifier := random_bytes(16)!
	enc_vin := aes_cbc(block_key(pk, h, block_key_verifier_input)!, salt_key, verifier, true)!
	vhash := hash_by(hash_alg, verifier)!
	enc_vval := aes_cbc(block_key(pk, h, block_key_verifier_value)!, salt_key, vhash, true)!
	enc_key := aes_cbc(block_key(pk, h, block_key_encrypted_key)!, salt_key, secret, true)!
	// package
	mut encrypted := []u8{cap: zip_data.len + 64}
	size := u64(zip_data.len)
	for i in 0 .. 8 {
		encrypted << u8((size >> u64(8 * i)) & 0xff)
	}
	mut off := 0
	mut seg := 0
	for off < zip_data.len {
		end := if off + segment_size > zip_data.len { zip_data.len } else { off + segment_size }
		mut chunk := zip_data[off..end].clone()
		for chunk.len % 16 != 0 {
			chunk << u8(0)
		}
		mut sbuf := salt_data.clone()
		sbuf << le32_bytes(seg)
		siv := fit(hash_by(hash_alg, sbuf)!, 16, 0x36)
		encrypted << aes_cbc(secret, siv, chunk, true)!
		off = end
		seg++
	}
	// data integrity: HMAC over the whole EncryptedPackage stream
	hmac_key := random_bytes(64)!
	hmac_value := hmac.new(hmac_key, encrypted, sha512.sum512, sha512.block_size)
	mut kbuf := salt_data.clone()
	kbuf << block_key_hmac_key
	iv_key := fit(hash_by(hash_alg, kbuf)!, 16, 0x36)
	mut vbuf := salt_data.clone()
	vbuf << block_key_hmac_value
	iv_val := fit(hash_by(hash_alg, vbuf)!, 16, 0x36)
	enc_hmac_key := aes_cbc(secret, iv_key, hmac_key, true)!
	enc_hmac_value := aes_cbc(secret, iv_val, hmac_value, true)!

	mut w := xml.new_writer()
	w.declaration()
	w.start('encryption', 'xmlns', 'http://schemas.microsoft.com/office/2006/encryption',
		'xmlns:p', 'http://schemas.microsoft.com/office/2006/keyEncryptor/password', 'xmlns:c',
		'http://schemas.microsoft.com/office/2006/keyEncryptor/certificate')
	w.empty('keyData', 'saltSize', '16', 'blockSize', '16', 'keyBits', '${key_bits}', 'hashSize',
		'64', 'cipherAlgorithm', 'AES', 'cipherChaining', 'ChainingModeCBC', 'hashAlgorithm',
		hash_alg, 'saltValue', b64(salt_data))
	w.empty('dataIntegrity', 'encryptedHmacKey', b64(enc_hmac_key), 'encryptedHmacValue',
		b64(enc_hmac_value))
	w.start('keyEncryptors')
	w.start('keyEncryptor', 'uri',
		'http://schemas.microsoft.com/office/2006/keyEncryptors/password')
	w.empty('p:encryptedKey', 'spinCount', '${spin}', 'saltSize', '16', 'blockSize', '16',
		'keyBits', '${key_bits}', 'hashSize', '64', 'cipherAlgorithm', 'AES', 'cipherChaining',
		'ChainingModeCBC', 'hashAlgorithm', hash_alg, 'saltValue', b64(salt_key),
		'encryptedVerifierHashInput', b64(enc_vin), 'encryptedVerifierHashValue', b64(enc_vval),
		'encryptedKeyValue', b64(enc_key))
	mut info := [u8(4), 0, 4, 0, 0x40, 0, 0, 0]
	info << w.str().bytes()
	return cfb.write([cfb.stream('EncryptionInfo', info), cfb.stream('EncryptedPackage', encrypted)])
}

// to_bytes_encrypted serialises the workbook and protects it with a password
// (agile encryption, SHA-512 / AES-256) the way Excel's "Encrypt with Password" does.
pub fn (mut wb Workbook) to_bytes_encrypted(password string) ![]u8 {
	if password == '' {
		return error('openvxl: an empty password does not encrypt anything')
	}
	return encrypt_package(wb.to_bytes()!, password)
}

// save_encrypted writes a password protected workbook to path.
pub fn (mut wb Workbook) save_encrypted(path string, password string) ! {
	data := wb.to_bytes_encrypted(password)!
	os.write_file_array(path, data) or { return error('openvxl: cannot write ${path}: ${err}') }
	wb.path = path
}

// ---------------------------------------------------------------- SHA-512 sheet/workbook protection

// hash_password_sha512 computes an ISO/IEC 29500 (Office 2013+) SHA-512
// worksheet/workbook protection hash with a random 16-byte salt and spin_count
// iterations.  Returns (hash_b64, salt_b64).
pub fn hash_password_sha512(password string, spin_count int) !(string, string) {
	spins := if spin_count > 0 { spin_count } else { 100000 }
	salt := random_bytes(16)!
	h := compute_sheet_hash('SHA-512', password, salt, spins)!
	return b64(h), b64(salt)
}

fn compute_sheet_hash(alg string, password string, salt []u8, spin_count int) ![]u8 {
	mut buf := salt.clone()
	buf << utf16le(password)
	mut h := hash_by(alg, buf)!
	for i in 0 .. spin_count {
		mut iter := h.clone()
		iter << le32_bytes(i)
		h = hash_by(alg, iter)!
	}
	return h
}

// verify_protection_password checks a plaintext password against either modern
// SHA-* hash fields or the legacy 16-bit XOR hash.
pub fn verify_protection_password(password string, legacy_hash string, alg string, hash_b64 string, salt_b64 string, spin_count int) bool {
	if hash_b64 != '' && salt_b64 != '' && alg != '' {
		salt := base64.decode(salt_b64)
		expected := base64.decode(hash_b64)
		computed := compute_sheet_hash(alg, password, salt, spin_count) or { return false }
		return computed == expected
	}
	if legacy_hash != '' {
		return hash_password(password).to_upper() == legacy_hash.to_upper()
	}
	return password == ''
}
