module GPhoto2::Web
  # When to delete a file from the camera after it's been sent
  # (see the `delete` parameter of `GET /cameras/:id/capture`).
  enum DeleteMode
    # Keeps the file.
    Never
    # Deletes the file only if it's been sent in full, keeping it otherwise
    # (i.e. when the client went away mid-download), not to be lost.
    OnSuccess
    # Deletes the file regardless, even if sending it failed.
    Always

    # Returns the mode named by the given query parameter *value*
    # (case-insensitive, `true` and `false` being accepted as the aliases
    # of `on_success` and `never`), or `nil` if it doesn't name any.
    def self.from_param?(value : String) : self?
      case value.downcase
      when "true"  then OnSuccess
      when "false" then Never
      else              parse?(value)
      end
    end

    # Returns `true` if the file is to be deleted after it's been sent
    # in full (*success* being `true`), or not.
    def delete?(*, success : Bool) : Bool
      case self
      in Never     then false
      in OnSuccess then success
      in Always    then true
      end
    end
  end
end
