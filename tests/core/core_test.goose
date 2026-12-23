// tests/core/core_test.goose (WS1): units, places, random numbers, and sin, cos, exp, log against values with 80 digits.
import core from "../../src/core";
import vec;
import binary;

fn close(a: f64, b: f64, by: f64) -> bool { return a - b <= by && b - a <= by; }

// How many representable numbers lie between two results.
fn steps_apart(a: f64, b: f64) -> i64 {
    let d = ordered(a) - ordered(b);
    return if d < 0 { -d } else { d };
}
fn ordered(x: f64) -> i64 {
    let bits = binary::bits_of_f64(x) as! i64;
    return if bits < 0 { -9223372036854775807 - 1 - bits } else { bits };
}

fn places() {
    let anchor = core::CellPos { x: 1000000000000, y: -5, z: 77 };
    // One cell is 6.25 cm; far from zero nothing is lost, because only the difference becomes a decimal.
    let m = core::metres(core::CellPos { x: 1000000000016, y: -5, z: 61 }, anchor);
    assert(m.x == 1.0 && m.y == 0.0 && m.z == -1.0);
    let half = core::cell_of(float3 { 0.03125, -0.03125, 0.0625 }, anchor);
    assert(half.cell.x == 1000000000000 && half.sub[0] == 16384);
    assert(half.cell.y == -6 && half.sub[1] == 16384);
    assert(half.cell.z == 78 && half.sub[2] == 0);
    // There and back again.
    var h: u32 = 1;
    for i in 0..20000 {
        h = h * 1664525 + 1013904223;
        let v = ((h >> 8) as f32) / 8192.0 - 1024.0;              // up to 1 km around the anchor
        let place = core::cell_of(float3 { v, -v, v * 0.5 }, anchor);
        let back = core::metres(place, anchor);
        assert(close(back.x, v, 0.000002) && close(back.y, -v, 0.000002) && close(back.z, v * 0.5, 0.000002));
        assert(place.sub[0] >= 0 && place.sub[1] >= 0 && place.sub[2] >= 0);
    }
    // Numbers that are none or too large give a place, never a crash.
    let none = binary::f64_of_bits(0x7ff8000000000000) as f32;
    let endless = binary::f64_of_bits(0x7ff0000000000000) as f32;
    let odd = core::cell_of(float3 { none, endless, -endless }, core::CellPos { .. });
    assert(odd.cell.x == 0 && odd.sub[0] == 0 && odd.cell.y > 1000000 && odd.cell.z < -1000000);
}

fn random() {
    // From the published algorithm (MurmurHash3, 32 bit), calculated by a second program.
    assert(core::rand(0, 0, core::CellPos { .. }, 0) == 1433404687);
    assert(core::rand(1, 2, core::CellPos { x: 3, y: 4, z: 5 }, 6) == 4207264421);
    assert(core::rand(0xdeadbeefcafebabe, 1234567890123, core::CellPos { x: -1, y: -1099511627776, z: 4611686018427387904 }, 7) == 3837841726);
    // Even: every one of the 32 bits is set about half of the time.
    var ones = [0; 32];
    for i in 0..20000 {
        let r = core::rand(42, i, core::CellPos { x: i / 7 }, 1);
        for b in 0..32 { ones[b] += (r >> (b as u32)) & 1; }
    }
    for b in 0..32 { assert(ones[b] > 9700 && ones[b] < 10300); }
}

fn functions() {
    var worst = 0;
    for i in 0..angles.len / 3 {
        let x = binary::f64_of_bits(angles[i * 3]);
        let s = steps_apart(core::exact_sin(x), binary::f64_of_bits(angles[i * 3 + 1]));
        let c = steps_apart(core::exact_cos(x), binary::f64_of_bits(angles[i * 3 + 2]));
        if s > 1 || c > 1 { print("angle ", x, ": sin ", s, " cos ", c); }
        worst = if s > worst { s } else { worst };
        worst = if c > worst { c } else { worst };
    }
    for i in 0..powers.len / 2 {
        let x = binary::f64_of_bits(powers[i * 2]);
        let e = steps_apart(core::exact_exp(x), binary::f64_of_bits(powers[i * 2 + 1]));
        if e > 1 { print("exp ", x, ": ", e); }
        worst = if e > worst { e } else { worst };
    }
    for i in 0..logs.len / 2 {
        let x = binary::f64_of_bits(logs[i * 2]);
        let e = steps_apart(core::exact_log(x), binary::f64_of_bits(logs[i * 2 + 1]));
        if e > 1 { print("log ", x, ": ", e); }
        worst = if e > worst { e } else { worst };
    }
    assert(worst <= 1);
    // Input that makes no sense gives a number that does.
    let none = binary::f64_of_bits(0x7ff8000000000000);
    let endless = binary::f64_of_bits(0x7ff0000000000000);
    for x in [none, endless, -endless, 1.0e300, -1.0e300] {
        assert(core::exact_sin(x) >= -1.0 && core::exact_sin(x) <= 1.0);
        assert(core::exact_cos(x) >= -1.0 && core::exact_cos(x) <= 1.0);
        assert(core::exact_exp(x) >= 0.0 && core::exact_exp(x) < endless);
        assert(core::exact_log(x) > -745.0 && core::exact_log(x) < 710.0);
    }
}

// Golden bits: the same on every processor and with every compiler, or phones and PCs would drift apart.
fn golden() -> u32 {
    var h: u32 = 0;
    for i in 0..40000 {
        let x = (i - 20000) * 0.0371;
        h = mix(h, core::exact_sin(x));
        h = mix(h, core::exact_cos(x * 13.0));
        h = mix(h, core::exact_exp(x * 0.9));
        h = mix(h, core::exact_log((i + 1) * 0.013));
    }
    return h;
}
fn mix(h: u32, x: f64) -> u32 {
    let b = binary::bits_of_f64(x);
    return core::stir(core::stir(h, b as! u32), (b >> 32) as! u32);
}

fn ::main() {
    places();
    random();
    functions();
    let g = golden();
    if g != 3903342961 { print("golden bits: ", g as i64); }
    assert(g == 3903342961);
}

// Correctly rounded: x, sin x, cos x / x, e^x / x, log x, as the bits of 64-bit decimals.
let angles: u64[] = [
    0x0000000000000000, 0x0000000000000000, 0x3ff0000000000000, 0x01a56e1fc2f8f359, 0x01a56e1fc2f8f359, 0x3ff0000000000000,
    0x3e45798ee2308c3a, 0x3e45798ee2308c3a, 0x3ff0000000000000, 0x3ee4f8b588e368f1, 0x3ee4f8b588e1e8a2, 0x3feffffffff920c8,
    0x3fb999999999999a, 0x3fb98eaecb8bcb2c, 0x3fefd712f9a817c1, 0x3fe0000000000000, 0x3fdeaee8744b05f0, 0x3fec1528065b7d50,
    0x3fe921fb54442d18, 0x3fe6a09e667f3bcc, 0x3fe6a09e667f3bcd, 0x3fe921fb54442d19, 0x3fe6a09e667f3bcd, 0x3fe6a09e667f3bcc,
    0x3ff0000000000000, 0x3feaed548f090cee, 0x3fe14a280fb5068c, 0x3ff921fb54442d18, 0x3ff0000000000000, 0x3c91a62633145c07,
    0x4000000000000000, 0x3fed18f6ead1b446, 0xbfdaa22657537205, 0x4008000000000000, 0x3fc210386db6d55b, 0xbfefae04be85e5d2,
    0x400921fb54442d18, 0x3ca1a62633145c07, 0xbff0000000000000, 0x4010000000000000, 0xbfe837b9dddc1eae, 0xbfe4eaa606db24c1,
    0x4016000000000000, 0xbfe693c94e0ab057, 0x3fe6ad6c3c07d448, 0x401921fb54442d18, 0xbcb1a62633145c07, 0x3ff0000000000000,
    0x4024000000000000, 0xbfe1689ef5f34f52, 0xbfead9ac890c6b1f, 0x4036000000000000, 0xbf8220a29f6eb9f4, 0xbfefffadd8d4acda,
    0x4059000000000000, 0xbfe03425b78c4db8, 0x3feb981dbf665fdf, 0x4076300000000000, 0xbeff9bd0307d1de3, 0xbfefffffffc18e4c,
    0x408f400000000000, 0x3fea75cc150a206b, 0x3fe1ff026793f1bb, 0x40c81cd6c8b43958, 0xbfe687d5890974a5, 0x3fe6b94c3bbe24b8,
    0x40f9639000000000, 0xbef40efdf1eb8de7, 0x3fefffffffe6da77, 0x412e847f00000000, 0xbfe833357b1489f3, 0x3fe4efdfc640fc4d,
    0x412e848000000000, 0xbfd6664b2568d867, 0x3fedf9df9906d32c, 0xbe45798ee2308c3a, 0xbe45798ee2308c3a, 0x3ff0000000000000,
    0xbee4f8b588e368f1, 0xbee4f8b588e1e8a2, 0x3feffffffff920c8, 0xbfb999999999999a, 0xbfb98eaecb8bcb2c, 0x3fefd712f9a817c1,
    0xbfe0000000000000, 0xbfdeaee8744b05f0, 0x3fec1528065b7d50, 0xbfe921fb54442d18, 0xbfe6a09e667f3bcc, 0x3fe6a09e667f3bcd,
    0xbfe921fb54442d19, 0xbfe6a09e667f3bcd, 0x3fe6a09e667f3bcc, 0xbff0000000000000, 0xbfeaed548f090cee, 0x3fe14a280fb5068c,
    0xbff921fb54442d18, 0xbff0000000000000, 0x3c91a62633145c07, 0xc000000000000000, 0xbfed18f6ead1b446, 0xbfdaa22657537205,
    0xc008000000000000, 0xbfc210386db6d55b, 0xbfefae04be85e5d2, 0xc1158139e19f26a6, 0x3fefadba1d69d030, 0x3fc21864b76a7a6f,
    0xc1254f7b4de6bc41, 0xbfeafcb2ec4589d8, 0x3fe13221206ebc95, 0x41126cb3c8c91e6c, 0xbfd9710e66c671b7, 0x3fed5ce82726a7dd,
    0xc12a18aeda73d2dc, 0x3feff83de3f3e76a, 0x3fa64711fc168435, 0x40f185402347c830, 0xbfe244fc7bbc6a81, 0xbfea45ac0674919a,
    0xc1106538aa29bbfe, 0x3fd21362b42aab69, 0xbfeeb27a9569e996, 0xc12afa444d07dbf8, 0xbfed9b3f408d08f9, 0xbfd8495b09c5a3de,
    0x40cd0bbbb24d45c0, 0xbfe7af0855f119ff, 0x3fe584f28118b93c, 0xc12c3aa15dc16262, 0x3feeb0e6c3a8ad2a, 0xbfd21e1669a33dfa,
    0xc10033250fb807b4, 0xbfefdb10e7109a07, 0x3fb8482ba4499582, 0xc12a41024e427481, 0xbfefb7ac6d893d2b, 0xbfc0f8ae3060c32b,
    0xc128fb1bf255fc60, 0xbfe1d7dde514abd9, 0x3fea904112e426b6, 0xc1026d8cf945b304, 0xbfef13c7c173a6e3, 0xbfce843855a14a99,
    0x4123f3107faa06d8, 0x3fefe653f5526b41, 0xbfb4404b3e2cfe91, 0xc126f61827c86326, 0x3fd5a701b8824ebf, 0xbfee1cee99d94f38,
    0xc120e464243e0f0c, 0x3fefa585f238939e, 0x3fc2f8a43769fc1a, 0x410f1c938ef929c8, 0x3feffcb2556c8883, 0xbf9d13d12e5f79f2,
    0x412b5373c5137304, 0x3fed2a9321304d86, 0x3fda54a9142ed5ce, 0x4102d2ef2d898ad0, 0xbfe76fc8a60de4c7, 0xbfe5c9c3c06ff657,
    0xc109397867d49564, 0x3fe6d1b4b80fa0d8, 0xbfe66f1cadfad9c6, 0x401aab97db8c2dba, 0x3fd7ffd6c588c74b, 0x3fedaa38466178e6,
    0xc0196430d11a74df, 0xbfb08a6b8bfdae13, 0x3fefeee1e75ac3fa, 0x40141300faeea636, 0xbfee830834a0f323, 0x3fd34a46a2b63d51,
    0xc00790529221ce40, 0xbfc8f16d91468c01, 0xbfef62f4954c8cac, 0xc013ebf589371746, 0x3feedb7aa3b13317, 0x3fd0f32afd53a635,
    0xc01567549a00ec34, 0x3fe9b200d684cbdb, 0x3fe3127e2ed09d5e, 0xc00573358a2809b6, 0xbfdc6e9c3e4489c4, 0xbfecab3b50a29819,
    0x4011b3fccbc6261a, 0xbfeeb1ce8a93fbde, 0xbfd217f2c3beb2c3, 0xc011e11b4b4752fe, 0x3fef10316747f8f3, 0xbfcebe71128acffd,
    0x3ff247479ffe6498, 0x3fed1bb8e1b9d671, 0x3fda9615eaa8465c, 0x3fff1dda9d42a8d8, 0x3fedc9bd0540abcb, 0xbfd761a46df07948,
    0xbffc953c3d459e20, 0xbfef424617db6638, 0xbfcb6364e7c1fb7e, 0x3fe563b79fe0d1e0, 0x3fe3d4fb559e1b73, 0x3fe91d157bcd6b61,
    0xc0187bdb750ca6eb, 0x3fc4acb23a150ad6, 0x3fef946f2007cc74, 0xc018a98ec0aabc1e, 0x3fbe0964291a5515, 0x3fefc76abc5028d6,
    0xc01077603a866cdd, 0x3fea7c7772f1caab, 0xbfe1f5301b243505, 0x4004346d9371af70, 0x3fe27d161460b708, 0xbfea1e4fb033a743,
    0xbff03825963cd2fc, 0xbfeb295a71e3fb6c, 0x3fe0eb4073e3d98f, 0xc004d0c5b77b486e, 0xbfe0715d29dbad4d, 0xbfeb73cf781abb3e,
    0x3ff32a75a1db3a50, 0x3fedcce995892f39, 0x3fd751711d603b31, 0xbfe4f930b3c05af8, 0xbfe380f3d2801097, 0x3fe95e8ef96cc5d6,
    0xc0066d14a685a3a0, 0xbfd53e0f322586f3, 0xbfee2f989a81f802, 0x40107c396842245a, 0xbfea92282bb37066, 0xbfe1d5086b6c2c85,
    0x4006499182eae8cc, 0x3fd6493893995d56, 0xbfedff49f2723c41, 0xc00ca943ccdaa1b6, 0x3fdb523ea98c7c8b, 0xbfecf0093e82925a,
];
let powers: u64[] = [
    0x0000000000000000, 0x3ff0000000000000, 0x3bc79ca10c924223, 0x3ff0000000000000, 0x3ee4f8b588e368f1, 0x3ff0000a7c5e340e,
    0xbee4f8b588e368f1, 0x3fefffeb07515653, 0x3fb999999999999a, 0x3ff1aec7b35a00d4, 0x3fd62e42fefa39ee, 0x3ff6a09e667f3bcc,
    0x3fd62e42fefa39ef, 0x3ff6a09e667f3bcc, 0x3ff0000000000000, 0x4005bf0a8b145769, 0xbff0000000000000, 0x3fd78b56362cef38,
    0x4004000000000000, 0x40285d6fd931e0bb, 0x4024000000000000, 0x40d5829dcf950560, 0xc024000000000000, 0x3f07cd79b5647c9b,
    0x4059000000000000, 0x48f3494a9b171bf5, 0xc059000000000000, 0x36ea8c1f14e2af5d, 0x4085e00000000000, 0x7f0d945df4f8ec8e,
    0x4086273333333333, 0x7fda796454e90694, 0x4086280000000000, 0x7fdd422d2be5dc9b, 0xc0861f3333333333, 0x001a4904f4342894,
    0x405a0c5d4be2ca40, 0x4953f5a2cfeb51d8, 0x4041a336a6d29b30, 0x431dad0751a3b80f, 0x4080698a3a30ddb0, 0x6f49dbf5374e633f,
    0x407413931158bc58, 0x5ce5846298f98a2c, 0xc0728e31ae56ea30, 0x2529ad573db94e49, 0x408501f5529e7b30, 0x7c8cb985b1857036,
    0xc080b5a9ccf34b47, 0x0fb7e8fd6c2725e7, 0xc05ca831f6886cb0, 0x3598b443176c4c94, 0x40767ff4f24dc198, 0x60649fff48ddaa43,
    0xc07e738be26ad7ec, 0x140100d5bf754f20, 0xc02ee73fe467d400, 0x3e8a22d26185ff28, 0xc08428e0f3dd2c5d, 0x05c3be1480b345d4,
    0x406d701203f2acb8, 0x552b0e3b2f8d9c4c, 0x407726632cda9cb0, 0x6154b8e40439ac23, 0x40598f1fcec5dac8, 0x49268fe2eb17f785,
    0x40806d59fb69b1d6, 0x6f54d22d8101e290, 0xc0704c0e4327a84b, 0x286c1855e3d103bb, 0x4071169dbf947fdc, 0x5895e44d54b2c2ef,
    0x406083c53f1d60fc, 0x4bd8591ac296cff9, 0x405bf69c3cdd30a8, 0x4a04ae2432d72b33, 0xc04ea8012f7bb5c0, 0x3a6756f0379e6005,
    0x407dbf473d961198, 0x6ad93dfe230c9587, 0x4083746da2c9ea3c, 0x7811d03e3098e80d, 0xc0422193f3824200, 0x3ca9b6f4ab4dd83a,
    0x406cba04d06bfff4, 0x54a76dbbfd529901, 0xbffc1dfdfa2695f0, 0x3fc614ae9ddaa770, 0x3fe9ca7d94f426dc, 0x4001e930ee6224ee,
    0x3fe2d51e493f4488, 0x3ffcd22cc6e5556c, 0x3fff8ee245732c78, 0x401cc04c07da4390, 0x3ff49a6a6b90ac1a, 0x400cfed92b3eaa82,
    0xbfeb925fa488b14c, 0x3fdb09e139414003, 0xbfdd3cc5a39d5db0, 0x3fe443df8e6fd332, 0x3fe59669858d5560, 0x3fff698c98697edd,
    0xbffe8e5438798d40, 0x3fc2f585076ae005, 0xbfc39cace9401380, 0x3feb7442a5eb62e1, 0xbff53eb2031cd638, 0x3fd0f6b5f7dc450f,
    0xbff88180a40ceab0, 0x3fcbabfa5af7791c, 0xbffc3a173e411c4a, 0x3fc5ee0986df0695, 0x3ff12abab24ca91c, 0x4007643a8cf0f867,
    0xbff7b8e3ca17d4f2, 0x3fcd0f926d37f9fb, 0xbff027141cd11b06, 0x3fd7521afc1045fc, 0xbfdbeab862a97108, 0x3fe4b006dcfc0214,
    0x3ff7c560abf8d880, 0x4011ac091bd2dc9c, 0xbffad7c186ab4828, 0x3fc7e951b93e7c97, 0xbfca041be64b75f0, 0x3fea1d46f5040ce5,
];
let logs: u64[] = [
    0x3ff0000000000000, 0x0000000000000000, 0x4000000000000000, 0x3fe62e42fefa39ef, 0x3fe0000000000000, 0xbfe62e42fefa39ef,
    0x3ff0000000000001, 0x3cafffffffffffff, 0x3fefffffffffffff, 0xbca0000000000000, 0x3ff6a09e667f3bcd, 0x3fd62e42fefa39f0,
    0x3ff6a09e667f3bce, 0x3fd62e42fefa39f3, 0x4024000000000000, 0x40026bb1bbb55516, 0x3fb999999999999a, 0xc0026bb1bbb55515,
    0x01a56e1fc2f8f359, 0xc085963447f87fb5, 0x7e37e43c8800759c, 0x4085963447f87fb5, 0x0000000000000001, 0xc0874385446d71c3,
    0x0010000000000000, 0xc086232bdd7abcd2, 0x7fefffffffffffff, 0x40862e42fefa39ef, 0x4008000000000000, 0x3ff193ea7aad030b,
    0x3fe6666666666666, 0xbfd6d3c324e13f50, 0x3ff4cccccccccccd, 0x3fd0ca937be1b9dc, 0x462cfcfe1735b767, 0x40514dd0dc27cc58,
    0x70545e8945acce3f, 0x4080c5e61b6fb254, 0x683d4cb965ce1c0c, 0x407befde4d5575e8, 0x6de1f38f848d7d4a, 0x407fd9408b049d60,
    0x23f6057c3ce70116, 0xc073635e3f6616d9, 0x353e3c5fcf7f4dfc, 0xc05da56e9b579198, 0x2e1ae7b10c7edbc2, 0xc068b70d4250c03e,
    0x706f9c3a3c7a6261, 0x4080cef5ac949e28, 0x79b6d5ac181d1ecf, 0x40840696e8730d56, 0x13deaf4cd09bdc30, 0xc07e8b5f2867a494,
    0x17105f9e4135e90f, 0xc07c54b90ec85d54, 0x1e187b9e148f7f97, 0xc077742a8afc273f, 0x1e451a7b3bb05625, 0xc07755458fce3934,
    0x3e08ba9b217f8e74, 0xc0350d5b818f0240, 0x4b301a59d5d8dfc8, 0x405f3177477a3d78, 0x21fbe5832c8f5424, 0xc074c279c94a9810,
    0x0154d84a17fecdcb, 0xc085b226d2040d95, 0x35b39111abcda686, 0xc05c5e64bc5c94d0, 0x2f6e504275e7d843, 0xc066e1709f890ce8,
    0x484fdf3955d13fbf, 0x4057382c73f07360, 0x3ffedfd56a6060a2, 0x3fe508e7a909b59b, 0x3ff892649d93ddfa, 0x3fdb74f18a54274f,
    0x3ff45f2dead9c5a1, 0x3fceeb85e8e1ad37, 0x3ff6d27d66f703a5, 0x3fd6bab6f8a948f5, 0x3ff83a92c438279a, 0x3fda8e9891db5fc2,
    0x3fe29776f4bd679e, 0xbfe160717f979775, 0x3ffd96bb169ce989, 0x3fe3ac7f938baf4e, 0x3ffab821eedb0c72, 0x3fe068d39fa4364c,
    0x3ffcfd024e0aae82, 0x3fe3048a200c5811, 0x3ffb2621e8ad854c, 0x3fe0eb84c38a84bc, 0x3ff16ac6a831b7ac, 0x3fb5b99ba06fd6bd,
    0x3ff19353712eaf26, 0x3fb80aece55f7908, 0x3fe4f84388e39e7a, 0xbfdb0cc15f3f0cd1, 0x3ff7391339338a3a, 0x3fd7d7e57d8bdea2,
    0x3fe2fce6b724c6b8, 0xbfe0b3af5eba1934, 0x3fe33b9147e8730e, 0xbfe04abfe10e083e, 0x3fea054832a4cd88, 0xbfca79eee70f3fdc,
    0x3fe7ca61aea8d990, 0xbfd2f8fe3c360d59, 0x3ff0294a25cd5bc9, 0x3f848a9d0c59e2b9, 0x3fe2860c8c9d414b, 0xbfe17e7964202ae0,
    0x3fe002ddd7669462, 0xbfe62887d397129c, 0x3fe742be55383f0d, 0xbfd46a00e6cb2f41, 0x3fe4decb4db195d6, 0xbfdb5aac8bdb95a5,
    0x3ff0ba04f4d759a8, 0x3fa6bd68a249cad3, 0x3fe1395ada6c0135, 0xbfe3d25e2ccdc519,
];
