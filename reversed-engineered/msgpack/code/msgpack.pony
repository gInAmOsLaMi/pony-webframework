"""
MessagePack binary serialization for Pony (reverse-engineered).

Encodes and decodes the MessagePack format: nil, bool, the integer
families (positive/negative fixint, uint8/16/32/64, int8/16/32/64),
float32/float64, str/bin families, array and map containers, and the
timestamp extension. Encoding goes through `buffered.Writer`; decoding
reads from a `Reader` that accepts chunked input, so a decoder can sit
on a stream boundary and ask for more bytes (`NotEnoughData`) instead of
requiring a complete buffer up front.

Zero-copy decoding (`message_pack_zero_copy_decoder.pony`) operates on
`Array[U8] val` inputs via `trim` views and `String.from_array`, avoiding
intermediate copies for str/bin payloads.
"""
