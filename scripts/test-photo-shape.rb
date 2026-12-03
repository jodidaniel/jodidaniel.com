#!/usr/bin/env ruby
# frozen_string_literal: true

# Unit tests for _plugins/photo_shape.rb: the build reads the About photo's
# size and transparency so the home page's photo slot can suit a landscape
# photo, an upright one and a cutout. Images are built in memory; no files,
# no network, no site build.
#
#   ruby scripts/test-photo-shape.rb

require "minitest/autorun"
require "tmpdir"
require "zlib"
require_relative "../_plugins/photo_shape"

class PhotoShapeTest < Minitest::Test
  def chunk(type, data)
    [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
  end

  # An RGBA PNG whose every row is `row` (an array of [r, g, b, a] pixels).
  def png(width, height, row: nil, color_type: 6, filter: 0)
    row ||= Array.new(width) { [10, 20, 30, 255] }
    raw = row.flatten
    raw = raw.each_with_index.map { |v, i| (v - (i >= 4 ? row.flatten[i - 4] : 0)) & 0xFF } if filter == 1
    line = [filter].pack("C") + raw.pack("C*")
    JodiPhotoShape::PNG_MAGIC +
      chunk("IHDR", [width, height, 8, color_type, 0, 0, 0].pack("NNC5")) +
      chunk("IDAT", Zlib::Deflate.deflate(line * height)) + chunk("IEND", "")
  end

  # An APP1 Exif segment whose first directory holds only the Orientation tag.
  def exif(orientation, order: "MM")
    short, long = order == "MM" ? %w[n N] : %w[v V]
    tiff = order.b + [42].pack(short) + [8].pack(long) + [1].pack(short) +
           [0x0112, 3].pack(short * 2) + [1].pack(long) + [orientation, 0].pack(short * 2) + [0].pack(long)
    payload = "Exif\x00\x00".b + tiff
    "\xFF\xE1".b + [payload.bytesize + 2].pack("n") + payload
  end

  def jpeg(width, height, extra: "".b)
    "\xFF\xD8".b + "\xFF\xE0".b + [4].pack("n") + "JF".b + extra +
      "\xFF\xC0".b + [11, 8, height, width].pack("nCnn") + "\x01\x11\x00\x00".b + "\xFF\xD9".b
  end

  def test_a_landscape_jpeg_is_wide
    shape = JodiPhotoShape.shape(jpeg(2400, 1750))
    assert_equal [2400, 1750], [shape["width"], shape["height"]]
    assert shape["wide"]
    refute shape["cutout"]
  end

  def test_a_square_or_upright_photo_is_not_wide
    refute JodiPhotoShape.shape(jpeg(400, 400))["wide"]
    refute JodiPhotoShape.shape(jpeg(800, 1000))["wide"]
    refute JodiPhotoShape.shape(jpeg(1100, 1000))["wide"], "barely landscape keeps the upright frame"
  end

  # A phone stores a portrait photo as landscape pixels plus an Orientation tag;
  # browsers show it upright, so it must get the upright frame.
  def test_a_jpeg_stored_sideways_is_measured_as_displayed
    [5, 6, 7, 8].each do |orientation|
      %w[MM II].each do |order|
        shape = JodiPhotoShape.shape(jpeg(2016, 1512, extra: exif(orientation, order: order)))
        assert_equal [1512, 2016], [shape["width"], shape["height"]], "orientation #{orientation} #{order}"
        refute shape["wide"], "orientation #{orientation} #{order}"
      end
    end
  end

  def test_an_upright_or_flipped_orientation_tag_changes_nothing
    [1, 2, 3, 4].each do |orientation|
      shape = JodiPhotoShape.shape(jpeg(2016, 1512, extra: exif(orientation)))
      assert_equal [2016, 1512], [shape["width"], shape["height"]]
      assert shape["wide"]
    end
  end

  def test_a_damaged_exif_segment_is_ignored
    cut = exif(6).byteslice(0, 20)
    cut = "\xFF\xE1".b + [cut.bytesize - 2].pack("n") + cut.byteslice(4..)
    junk = "\xFF\xE1".b + [10].pack("n") + "Exif\x00\x00XX".b
    [cut, junk].each do |segment|
      shape = JodiPhotoShape.shape(jpeg(2016, 1512, extra: segment))
      assert_equal [2016, 1512], [shape["width"], shape["height"]]
    end
  end

  # A crafted PNG: 64 MB of pixel data in about 60 KB of file. Only the first
  # row may be inflated, a slice of input at a time.
  def test_inflating_a_png_is_bounded
    bomb = Zlib::Deflate.deflate("\x00".b * (64 * 1024 * 1024), Zlib::BEST_COMPRESSION)
    file = JodiPhotoShape::PNG_MAGIC + chunk("IHDR", [4, 5, 8, 6, 0, 0, 0].pack("NNC5")) + chunk("IDAT", bomb) + chunk("IEND", "")
    row = JodiPhotoShape.png_first_row(file, 17)
    assert_operator row.bytesize, :<=, 17 + JodiPhotoShape::INFLATE_SLICE * 1032
    assert JodiPhotoShape.shape(file)["cutout"], "all-zero pixels are transparent corners"
  end

  def test_an_absurdly_wide_png_is_not_examined
    wide = JodiPhotoShape::PNG_MAGIC + chunk("IHDR", [JodiPhotoShape::MAX_ROW_PIXELS + 1, 5, 8, 6, 0, 0, 0].pack("NNC5")) +
           chunk("IDAT", Zlib::Deflate.deflate("\x00".b * 64)) + chunk("IEND", "")
    refute JodiPhotoShape.shape(wide)["cutout"]
  end

  def test_an_opaque_png_is_not_a_cutout
    shape = JodiPhotoShape.shape(png(4, 5))
    assert_equal [4, 5], [shape["width"], shape["height"]]
    refute shape["cutout"]
  end

  def test_transparent_top_corners_make_a_cutout
    row = [[0, 0, 0, 0], [200, 150, 150, 255], [200, 150, 150, 255], [0, 0, 0, 0]]
    assert JodiPhotoShape.shape(png(4, 5, row: row))["cutout"]
    assert JodiPhotoShape.shape(png(4, 5, row: row, filter: 1))["cutout"], "a Sub-filtered row is unfiltered first"
  end

  def test_one_opaque_corner_is_not_a_cutout
    row = [[0, 0, 0, 0], [200, 150, 150, 255], [200, 150, 150, 255], [9, 9, 9, 255]]
    refute JodiPhotoShape.shape(png(4, 5, row: row))["cutout"]
    refute JodiPhotoShape.shape(png(4, 5, row: row, filter: 1))["cutout"]
  end

  def test_a_png_without_an_alpha_channel_is_not_a_cutout
    refute JodiPhotoShape.shape(png(4, 5, color_type: 2))["cutout"]
  end

  def test_damaged_and_unsupported_files_are_unknown
    [nil, "", "not an image", "RIFF....WEBP", png(4, 5).byteslice(0, 20), "\xFF\xD8\xFF".b].each do |bytes|
      assert_equal JodiPhotoShape::UNKNOWN, JodiPhotoShape.shape(bytes)
    end
  end

  def test_read_refuses_a_path_outside_the_site
    Dir.mktmpdir do |dir|
      site = File.join(dir, "site")
      Dir.mkdir(site)
      File.binwrite(File.join(site, "in.jpg"), jpeg(3, 2))
      File.binwrite(File.join(dir, "out.jpg"), jpeg(3, 2))
      assert_equal jpeg(3, 2), JodiPhotoShape.read(site, "/in.jpg")
      assert_nil JodiPhotoShape.read(site, "/../out.jpg")
      assert_nil JodiPhotoShape.read(site, "/missing.jpg")
      assert_nil JodiPhotoShape.read(site, "")
      assert_nil JodiPhotoShape.read(site, nil)
    end
  end
end
