require "../../spec_helper"

describe "routes" do
  describe "/exit" do
    it "is available only through `HEAD`" do
      Kemal::RouteHandler::INSTANCE.allowed_methods("/exit").should eq %w[HEAD]
    end
  end
end
