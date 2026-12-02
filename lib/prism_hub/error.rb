# © 2026 aiaiaiai · aiaiaiai.org

module PrismHub
  class Error < StandardError
    attr_reader :code, :details

    def initialize(code, message, details: nil)
      super(message)
      @code = code
      @details = details
    end
  end

  class InputError < Error; end
  class UnknownChannelError < Error; end
  class ExecutionUnavailableError < Error; end
  class ConfigurationError < Error; end
  class CredentialConflictError < Error; end
  class CredentialNotFoundError < Error; end
  class ServicePrincipalConflictError < Error; end
  class ServicePrincipalNotFoundError < Error; end
  class WorkspaceNotFoundError < Error; end
  class UserIdentityConflictError < Error; end
  class UserIdentityNotFoundError < Error; end
  class ProviderIdentityBindingConflictError < Error; end
  class ProviderIdentityBindingNotFoundError < Error; end
  class WorkspaceMembershipConflictError < Error; end
  class WorkspaceMembershipNotFoundError < Error; end
  class BotInstanceConflictError < Error; end
  class BotInstanceNotFoundError < Error; end
  class AlertSubscriptionConflictError < Error; end
  class TelegramSurfaceBindingConflictError < Error; end
  class TelegramSurfaceBindingNotFoundError < Error; end
  class PublicUserIdConflictError < Error; end
  class IdentityOnboardingDeniedError < Error; end
  class AuthorisationError < Error; end
  class StateUnavailableError < Error; end
  # The state service refused a request. `code` is its own error name.
  class StateRefusal < Error
    attr_reader :status

    def initialize(code, message, status:)
      super(code, message)
      @status = status
    end
  end
end
