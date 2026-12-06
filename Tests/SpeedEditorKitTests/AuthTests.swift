import Testing
@testable import SpeedEditorKit

// Vecteurs défi → réponse publiés par le projet FreeWheel (MIT, brinkercode/freewheel,
// crates/freewheel-core/src/auth_vectors.txt, v1.1.4), eux-mêmes générés depuis
// la description de référence (smunaut/blackmagic-misc). Données seulement : voir NOTICE.md.
let referenceVectors: [(UInt64, UInt64)] = [
    (0x0000_0000_0000_0000, 0x3ae1_206f_97c1_0bc8),
    (0x0123_4567_89ab_cdef, 0xe5c7_b689_e996_7608),
    (0xfedc_ba98_7654_3210, 0xc4a7_da47_61c7_69e8),
    (0xdead_beef_cafe_babe, 0xbd48_870e_672c_f5fa),
    (0x0000_0000_0000_0007, 0x751b_f623_f42e_0ade),
    (0xffff_ffff_ffff_ffff, 0x61a3_f647_4ff2_36c6),
    (0x8000_0000_0000_0001, 0x2b1a_b32b_ebf2_44c6),
    (0x5a5a_5a5a_5a5a_5a5a, 0x78e6_e0b2_8592_df00),
]

@Test("La réponse correspond aux vecteurs de référence", arguments: referenceVectors.indices)
func authMatchesReference(_ i: Int) {
    let (challenge, expected) = referenceVectors[i]
    #expect(SpeedEditorAuth.response(to: challenge) == expected)
}

@Test func rotationIsRightByEightBits() {
    #expect(SpeedEditorAuth.rotateRight8(0x0123_4567_89ab_cdef) == 0xef01_2345_6789_abcd)
}
