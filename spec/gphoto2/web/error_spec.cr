require "../../spec_helper"

describe GPhoto2::Web do
  describe ".error_payload" do
    it "returns the message for a generic error" do
      payload = GPhoto2::Web.error_payload(ArgumentError.new("Missing file"))
      payload.to_json.should eq %({"error":{"message":"Missing file"}})
    end

    it "returns an empty message for a generic error without one" do
      payload = GPhoto2::Web.error_payload(Exception.new)
      payload.to_json.should eq %({"error":{"message":""}})
    end

    it "returns the message and the code for a gphoto2 error" do
      payload = GPhoto2::Web.error_payload(GPhoto2::Error.new("I/O problem", -7))
      payload.to_json.should eq %({"error":{"message":"I/O problem","code":-7}})
    end

    it "returns an empty message for a gphoto2 error without one" do
      payload = GPhoto2::Web.error_payload(GPhoto2::Error.new(nil, -7))
      payload.to_json.should eq %({"error":{"message":"","code":-7}})
    end

    it "returns the message and the code for a gphoto2 context error" do
      cause = GPhoto2::Error.new("I/O problem", -7)
      error = GPhoto2::Context::Error.new("Could not claim the USB device", -7, cause)
      payload = GPhoto2::Web.error_payload(error)
      payload.to_json.should eq %({"error":{"message":"Could not claim the USB device","code":-7}})
    end

    it "returns the given message" do
      payload = GPhoto2::Web.error_payload("Not found")
      payload.to_json.should eq %({"error":{"message":"Not found"}})
    end
  end
end
