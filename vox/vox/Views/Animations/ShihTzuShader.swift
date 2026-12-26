/// Totti as she looks in her photos: a real coat, hair by hair.
enum ShihTzuShader {
  static let source = FurShader.source(
    shape: ShihTzuCoat.source, groom: ShihTzuGroom.source, face: ShihTzuFace.source)
}
