require "../../spec_helper"

private def storage_info(fields, **values)
  info = LibGPhoto2::CameraStorageInformation.new
  info.fields = fields
  values[:basedir]?.try { |value| value.to_slice.copy_to(info.basedir.to_unsafe, value.bytesize) }
  values[:label]?.try { |value| value.to_slice.copy_to(info.label.to_unsafe, value.bytesize) }
  values[:type]?.try { |value| info.type = value }
  values[:fstype]?.try { |value| info.fstype = value }
  values[:access]?.try { |value| info.access = value }
  values[:capacitykbytes]?.try { |value| info.capacitykbytes = value }
  values[:freekbytes]?.try { |value| info.freekbytes = value }
  values[:freeimages]?.try { |value| info.freeimages = value }
  GPhoto2::CameraStorageInfo.new(info)
end

describe GPhoto2::CameraStorageInfo do
  describe "#to_json" do
    it "serializes the reported fields" do
      info = storage_info(
        LibGPhoto2::CameraStorageInfoFields::All,
        basedir: "/store_00010001",
        label: "Slot 1",
        type: LibGPhoto2::CameraStorageType::RemovableRam,
        fstype: LibGPhoto2::CameraStorageFilesystemType::Dcf,
        access: LibGPhoto2::CameraStorageAccessType::ReadWrite,
        capacitykbytes: 15_558_144_u64,
        freekbytes: 14_936_704_u64,
        freeimages: 1835_u64,
      )

      JSON.parse(info.to_json).should eq(JSON.parse(<<-JSON))
        {
          "base_dir": "/store_00010001",
          "label": "Slot 1",
          "description": "",
          "type": "removable_ram",
          "filesystem_type": "dcf",
          "access": "read_write",
          "writable": true,
          "capacity_kbytes": 15558144,
          "free_kbytes": 14936704,
          "free_images": 1835
        }
        JSON
    end

    it "serializes the fields not reported as null" do
      info = storage_info(
        LibGPhoto2::CameraStorageInfoFields::Base,
        basedir: "/",
      )

      JSON.parse(info.to_json).should eq(JSON.parse(<<-JSON))
        {
          "base_dir": "/",
          "label": null,
          "description": null,
          "type": null,
          "filesystem_type": null,
          "access": null,
          "writable": null,
          "capacity_kbytes": null,
          "free_kbytes": null,
          "free_images": null
        }
        JSON
    end
  end
end
