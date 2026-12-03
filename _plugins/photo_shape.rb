# frozen_string_literal: true

# Tells the home layout what shape the About photo is, so the photo slot can
# suit whatever the owner uploads in /admin without her choosing a layout:
#
#   {% assign shape = about.photo | photo_shape %}
#   shape.width, shape.height   pixel size as displayed (nil when unknown): a
#                               JPEG a phone stored sideways (EXIF Orientation
#                               5 to 8) is reported turned upright, the way
#                               browsers show it
#   shape.wide                  true for a landscape photo (15% wider than tall)
#   shape.cutout                true for a PNG whose top corners are transparent,
#                               that is, a figure cut out of its background
#
# WHY A PLUGIN. Neither Liquid nor CSS can see an image's proportions or its
# transparency before it loads, and waiting for script to measure it would
# shift the first screen. The file is in the repo at build time, so the build
# reads its header (and, for a PNG with an alpha channel, its first row of
# pixels). Nothing is decoded beyond that, and no gem is needed.
#
# An unreadable, missing or unsupported file (WebP, SVG) answers "unknown": the
# layout then uses its default upright frame, which suits any image.
#
# Unit tests: scripts/test-photo-shape.rb

require "zlib"

module JodiPhotoShape
  WIDE_RATIO = 1.15
  PNG_MAGIC = "\x89PNG\r\n\x1a\n".b
  # JPEG start-of-frame markers, the segments that carry the image size.
  JPEG_SOF = [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF].freeze
  # EXIF Orientation values that turn the picture a quarter turn for display.
  QUARTER_TURNS = [5, 6, 7, 8].freeze
  # Limits for the one piece of PNG pixel data that is inflated. A PNG wider
  # than MAX_ROW_PIXELS is not examined for transparency, and compressed data is
  # fed to zlib INFLATE_SLICE bytes at a time, stopping as soon as the first
  # row is there. Deflate expands at most about 1032:1, so whatever a crafted
  # file claims, this never holds more than the row plus about a megabyte.
  MAX_ROW_PIXELS = 20_000
  INFLATE_SLICE = 1024
  UNKNOWN = { "width" => nil, "height" => nil, "wide" => false, "cutout" => false }.freeze

  module_function

  # Pure: bytes in, shape out. Never raises on a damaged file.
  def shape(bytes)
    size = png_size(bytes) || jpeg_size(bytes)
    return UNKNOWN unless size

    width, height = size
    return UNKNOWN unless width.positive? && height.positive?

    {
      "width" => width,
      "height" => height,
      "wide" => width.to_f / height >= WIDE_RATIO,
      "cutout" => png_corners_transparent?(bytes)
    }
  rescue StandardError
    UNKNOWN
  end

  def png_size(bytes)
    return nil unless bytes && bytes.byteslice(0, 8) == PNG_MAGIC && bytes.byteslice(12, 4) == "IHDR"

    bytes.byteslice(16, 8).unpack("NN")
  end

  # The size a JPEG is DISPLAYED at: the stored size, with width and height
  # swapped when an EXIF Orientation tag (which precedes the frame header)
  # says the picture is stored on its side.
  def jpeg_size(bytes)
    return nil unless bytes && bytes.byteslice(0, 2) == "\xFF\xD8".b

    pos = 2
    sideways = false
    while pos + 9 < bytes.bytesize
      return nil unless bytes.getbyte(pos) == 0xFF

      marker = bytes.getbyte(pos + 1)
      if marker == 0xFF
        pos += 1
        next
      end
      length = bytes.byteslice(pos + 2, 2).unpack1("n")
      if JPEG_SOF.include?(marker)
        height, width = bytes.byteslice(pos + 5, 4).unpack("nn")
        return sideways ? [height, width] : [width, height]
      end
      if marker == 0xE1
        sideways = true if QUARTER_TURNS.include?(exif_orientation(bytes.byteslice(pos + 4, [length - 2, 0].max)))
      end
      pos += 2 + length
    end
    nil
  end

  # The Orientation tag (0x0112) from an APP1 segment's payload, or nil. Reads
  # only the first image directory, and never past the payload it was given.
  def exif_orientation(payload)
    return nil unless payload && payload.byteslice(0, 6) == "Exif\x00\x00".b

    tiff = payload.byteslice(6..) || "".b
    short, long = case tiff.byteslice(0, 2)
                  when "II" then %w[v V]
                  when "MM" then %w[n N]
                  else return nil
                  end
    offset = tiff.byteslice(4, 4)&.unpack1(long)
    count = offset && tiff.byteslice(offset, 2)&.unpack1(short)
    return nil unless count

    count.times do |i|
      entry = tiff.byteslice(offset + 2 + i * 12, 12)
      return nil unless entry && entry.bytesize == 12
      return entry.byteslice(8, 2).unpack1(short) if entry.byteslice(0, 2).unpack1(short) == 0x0112
    end
    nil
  end

  # A cutout has nothing in its top corners. Only 8- or 16-bit PNGs with a
  # real alpha channel (color types 4 and 6), not interlaced, are examined; the
  # first row of pixels is inflated and unfiltered (on the first row every PNG
  # filter depends only on the pixel to the left).
  def png_corners_transparent?(bytes)
    width, = png_size(bytes)
    return false unless width&.between?(1, MAX_ROW_PIXELS)

    depth, color_type, _compression, _filter, interlace = bytes.byteslice(24, 5).unpack("C5")
    return false unless [4, 6].include?(color_type) && [8, 16].include?(depth) && interlace.zero?

    pixel = (color_type == 6 ? 4 : 2) * (depth / 8)
    row = png_first_row(bytes, 1 + width * pixel)
    return false unless row

    filter = row.getbyte(0)
    line = row.byteslice(1, width * pixel).bytes
    line.each_index do |i|
      left = i >= pixel ? line[i - pixel] : 0
      line[i] = (line[i] + { 0 => 0, 1 => left, 2 => 0, 3 => left / 2, 4 => left }.fetch(filter)) & 0xFF
    end
    alpha_bytes = depth / 8
    first_alpha = line[pixel - alpha_bytes, alpha_bytes]
    last_alpha = line[-alpha_bytes, alpha_bytes]
    (first_alpha + last_alpha).all?(&:zero?)
  end

  # The first `wanted` bytes of the PNG's pixel data, or nil. Bounded: see
  # INFLATE_SLICE. A file whose data would inflate to gigabytes costs the
  # same as an honest one, because inflating stops at `wanted`.
  def png_first_row(bytes, wanted)
    inflater = Zlib::Inflate.new
    out = +"".b
    pos = 8
    while pos + 8 <= bytes.bytesize && out.bytesize < wanted
      length = bytes.byteslice(pos, 4).unpack1("N")
      type = bytes.byteslice(pos + 4, 4)
      break if type == "IEND"

      if type == "IDAT"
        data = bytes.byteslice(pos + 8, length) || "".b
        fed = 0
        while fed < data.bytesize && out.bytesize < wanted
          out << inflater.inflate(data.byteslice(fed, INFLATE_SLICE))
          fed += INFLATE_SLICE
        end
      end
      pos += 12 + length
    end
    out.bytesize >= wanted ? out : nil
  ensure
    inflater&.close
  end

  # The file a site-relative path names, or nil when it is not a regular file
  # inside the site source (a path that climbs out is refused, not followed).
  def read(source, path)
    return nil unless path.is_a?(String) && !path.strip.empty?

    root = File.realpath(source)
    file = File.expand_path(path.sub(%r{\A/+}, ""), root)
    return nil unless File.file?(file)

    real = File.realpath(file)
    return nil unless real.start_with?(root + File::SEPARATOR)

    File.binread(real)
  rescue SystemCallError
    nil
  end

  module Filter
    def photo_shape(path)
      site = @context.registers[:site]
      JodiPhotoShape.shape(JodiPhotoShape.read(site.source, path))
    end
  end
end

Liquid::Template.register_filter(JodiPhotoShape::Filter) if defined?(Liquid::Template)
