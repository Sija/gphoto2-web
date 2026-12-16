require "../../spec_helper"

describe GPhoto2::Web::CameraWrapper do
  describe "ClosedError" do
    it "isn't a `GPhoto2::Exception`" do
      GPhoto2::Web::CameraWrapper::ClosedError.new.is_a?(GPhoto2::Exception).should be_false
    end
  end
end
