require "../../spec_helper"

private alias ByteRange = GPhoto2::Web::ByteRange

private def parse(value, total = 1000)
  ByteRange.parse(value, total)
end

describe ByteRange do
  describe "#size" do
    it "counts both ends" do
      ByteRange.new(0, 0).size.should eq(1)
      ByteRange.new(10, 19).size.should eq(10)
    end
  end

  describe "#content_range" do
    it "returns the header value" do
      ByteRange.new(0, 99).content_range(1000).should eq("bytes 0-99/1000")
    end
  end

  describe ".coalesce" do
    it "merges overlapping ranges" do
      ByteRange.coalesce([ByteRange.new(0, 99), ByteRange.new(50, 149)])
        .should eq([ByteRange.new(0, 149)])
    end

    it "merges contained ranges" do
      ByteRange.coalesce([ByteRange.new(0, 999), ByteRange.new(10, 19)])
        .should eq([ByteRange.new(0, 999)])
    end

    it "merges adjoining ranges, regardless of their order" do
      ByteRange.coalesce([ByteRange.new(100, 199), ByteRange.new(0, 99), ByteRange.new(200, 200)])
        .should eq([ByteRange.new(0, 200)])
    end

    it "keeps separate ranges apart" do
      ByteRange.coalesce([ByteRange.new(500, 999), ByteRange.new(0, 0), ByteRange.new(2, 2)])
        .should eq([ByteRange.new(0, 0), ByteRange.new(2, 2), ByteRange.new(500, 999)])
    end

    it "leaves the given ranges intact" do
      ranges = [ByteRange.new(10, 19), ByteRange.new(0, 0)]
      ByteRange.coalesce(ranges)
      ranges.should eq([ByteRange.new(10, 19), ByteRange.new(0, 0)])
    end

    it "handles edge cases" do
      ByteRange.coalesce([] of ByteRange).should eq([] of ByteRange)
      ByteRange.coalesce([ByteRange.new(0, UInt64::MAX), ByteRange.new(UInt64::MAX, UInt64::MAX)])
        .should eq([ByteRange.new(0, UInt64::MAX)])
    end
  end

  describe ".parse" do
    it "parses a closed range" do
      parse("bytes=0-99").should eq([ByteRange.new(0, 99)])
    end

    it "parses an open-ended range" do
      parse("bytes=500-").should eq([ByteRange.new(500, 999)])
    end

    it "parses a suffix range" do
      parse("bytes=-100").should eq([ByteRange.new(900, 999)])
    end

    it "clamps ranges to the size" do
      parse("bytes=900-2000").should eq([ByteRange.new(900, 999)])
      parse("bytes=-2000").should eq([ByteRange.new(0, 999)])
      parse("bytes=0-99999999999999999999999").should eq([ByteRange.new(0, 999)])
    end

    it "parses multiple ranges" do
      parse("bytes=0-0, -1").should eq([ByteRange.new(0, 0), ByteRange.new(999, 999)])
    end

    it "accepts unit in any case" do
      parse("Bytes=0-0").should eq([ByteRange.new(0, 0)])
    end

    it "ignores empty list elements" do
      parse("bytes=, 0-0 ,").should eq([ByteRange.new(0, 0)])
    end

    it "drops unsatisfiable ranges" do
      parse("bytes=1000-, 0-0").should eq([ByteRange.new(0, 0)])
      parse("bytes=1000-1999").should eq([] of ByteRange)
      parse("bytes=-0").should eq([] of ByteRange)
      parse("bytes=0-0", total: 0).should eq([] of ByteRange)
      parse("bytes=-5", total: 0).should eq([] of ByteRange)
    end

    it "returns nil for headers to be ignored" do
      parse("items=0-99").should be_nil
      parse("bytes 0-99").should be_nil
      parse("bytes=").should be_nil
      parse("bytes=99").should be_nil
      parse("bytes=99-0").should be_nil
      parse("bytes=a-b").should be_nil
      parse("bytes=+1-2").should be_nil
      parse("bytes=-").should be_nil
      parse("bytes=0-99, x").should be_nil
    end
  end
end
