require "../../spec_helper"

private alias DeleteMode = GPhoto2::Web::DeleteMode

describe DeleteMode do
  describe ".from_param?" do
    it "parses the mode names" do
      DeleteMode.from_param?("never").should eq(DeleteMode::Never)
      DeleteMode.from_param?("on_success").should eq(DeleteMode::OnSuccess)
      DeleteMode.from_param?("always").should eq(DeleteMode::Always)
    end

    it "ignores the case" do
      DeleteMode.from_param?("ALWAYS").should eq(DeleteMode::Always)
      DeleteMode.from_param?("True").should eq(DeleteMode::OnSuccess)
    end

    it "accepts booleans as aliases" do
      DeleteMode.from_param?("true").should eq(DeleteMode::OnSuccess)
      DeleteMode.from_param?("false").should eq(DeleteMode::Never)
    end

    it "returns nil for unknown values" do
      DeleteMode.from_param?("sometimes").should be_nil
      DeleteMode.from_param?("1").should be_nil
    end
  end

  describe "#delete?" do
    it "never deletes with Never" do
      DeleteMode::Never.delete?(success: true).should be_false
      DeleteMode::Never.delete?(success: false).should be_false
    end

    it "deletes only on success with OnSuccess" do
      DeleteMode::OnSuccess.delete?(success: true).should be_true
      DeleteMode::OnSuccess.delete?(success: false).should be_false
    end

    it "always deletes with Always" do
      DeleteMode::Always.delete?(success: true).should be_true
      DeleteMode::Always.delete?(success: false).should be_true
    end
  end
end
