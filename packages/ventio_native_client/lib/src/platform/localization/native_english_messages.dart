// First-party English UI fallbacks. Keys are stable message identifiers.
const ventioNativeEnglishMessages = <String, String>{
  'native.ui.host_wizard_brand': 'Ventio',
  'native.ui.host_wizard_title': 'Set up your Host',
  'native.ui.host_wizard_organization': 'Organization',
  'native.ui.host_wizard_organization_details':
      'Set up your business structure.',
  'native.ui.host_wizard_owner': 'Owner Account',
  'native.ui.host_wizard_owner_details': 'Create your administrator account.',
  'native.ui.host_wizard_prepare': 'Prepare Host',
  'native.ui.host_wizard_prepare_details': 'Get your Host ready for work.',
  'native.ui.host_wizard_next': 'Next',
  'native.ui.host_wizard_back': 'Back',
  'native.ui.host_wizard_advanced': 'Advanced Identifiers',
  'native.ui.host_wizard_organization_name': 'Organization Name',
  'native.ui.host_wizard_company_name': 'Company Name',
  'native.ui.host_wizard_branch_name': 'Branch Name',
  'native.ui.host_wizard_technical_details': 'Technical Details',
  'native.ui.first_run_title': 'Welcome to Ventio',
  'native.ui.first_run_heading': 'Set Device Role',
  'native.ui.first_run_explanation': 'How will this device be used?',
  'native.ui.first_run_host_title': 'Host',
  'native.ui.first_run_host_details':
      'Run Host services and store the organization data.',
  'native.ui.first_run_continue': 'Continue',
  'native.ui.first_run_advanced_recovery': 'Advanced Setup & Recovery',
  'native.ui.onboarding_step_role': 'Role',
  'native.ui.onboarding_step_setup': 'Setup',
  'native.ui.onboarding_step_sign_in': 'Sign In',
  'native.ui.first_run_client_title': 'Client',
  'native.ui.first_run_client_details':
      'Connect to an existing Host in your organization.',
  'native.ui.first_run_connect': 'Connect',
  'native.app.title': 'Ventio Application Builder',
  'native.ui.users_permissions': 'Users & permissions',
  'native.ui.host_overview': 'Host overview',
  'native.ui.host_settings': 'Host settings',
  'native.ui.host_administration': 'Host administration',
  'native.ui.no_host_connection_configured': 'No Host connection configured',
  'native.ui.host_settings_connection_missing_details':
      'Configure this device to connect to a Host. Local settings do not change Host-side users or permissions.',
  'native.ui.device_host_connection': 'Host connection on this device',
  'native.ui.host_address': 'Host address',
  'native.ui.tenant': 'Tenant',
  'native.ui.company': 'Company',
  'native.ui.branch': 'Branch',
  'native.ui.host_session_not_verified': 'Host session is not verified',
  'native.ui.host_settings_session_unavailable_details':
      'The saved connection profile is visible, but this screen could not verify a current Host identity. No Host permissions are displayed.',
  'native.ui.selected_host_scope_not_granted':
      'Selected Host scope is not currently granted',
  'native.ui.host_settings_scope_unavailable_details':
      'The Host session does not include the selected company and branch. Reconfigure this device with an authorized scope.',
  'native.ui.verified_host_session': 'Verified Host session',
  'native.ui.actor_identifier': 'Actor ID',
  'native.ui.device_identifier': 'Device ID',
  'native.ui.credential_storage': 'Credential storage',
  'native.ui.secure_device_credential_vault':
      'Protected credential vault on this device',
  'native.ui.permissions_for_selected_scope':
      'Permissions for the selected company and branch',
  'native.ui.no_permissions_for_selected_scope':
      'No permissions are granted for this scope.',
  'native.ui.host_connection_security': 'Connection security',
  'native.ui.lan_host_listener': 'LAN Host listener',
  'native.ui.lan_endpoint': 'HTTPS endpoint',
  'native.ui.lan_ip_endpoints': 'Current private IP endpoints',
  'native.ui.lan_certificate_fingerprint':
      'TLS certificate SHA-256 fingerprint',
  'native.ui.copy_tls_fingerprint': 'Copy TLS fingerprint',
  'native.ui.tls_fingerprint_copied': 'TLS fingerprint copied.',
  'native.ui.lan_public_certificate': 'Public TLS certificate',
  'native.ui.lan_certificate_trust_notice':
      'The certificate is self-signed. A Client must verify and explicitly trust its fingerprint before pairing.',
  'native.ui.host_settings_security_details':
      'Remote Host connections use HTTPS with standard certificate validation. Stored credentials are never displayed here, and the Host checks authorization on each request.',
  'native.ui.host_certificate_trust_title': 'Host certificate trust',
  'native.ui.host_certificate_trust_details':
      'For a Host certificate renewal, confirm the new SHA-256 fingerprint with the Host administrator through a separate authenticated channel. Ventio checks that exact certificate and then validates its hostname and validity before replacing only this endpoint’s saved certificate pin. The Client identity, credential, SQLite data, and pending operations remain unchanged.',
  'native.ui.host_certificate_fingerprint_label':
      'Independently confirmed Host SHA-256 fingerprint',
  'native.ui.host_certificate_trust_action': 'Verify and update Host trust',
  'native.ui.host_certificate_fingerprint_invalid':
      'Enter a valid 64-character SHA-256 fingerprint confirmed through a separate authenticated channel.',
  'native.ui.host_certificate_trust_updated':
      'The Host certificate was verified and this endpoint’s saved trust was updated. Client credentials and pending operations were not changed.',
  'native.ui.host_certificate_trust_failed':
      'Host trust was not changed. Check the independently confirmed fingerprint, HTTPS endpoint name, and certificate validity; the existing pin and Client credentials remain in place.',
  'native.ui.configure_host_connection': 'Configure Host connection',
  'native.ui.change_host_connection': 'Change Host connection',
  'native.ui.host_settings_device_local_notice':
      'These settings apply to this device. They do not grant Host permissions or change server configuration.',
  'native.ui.invalid_saved_host_address': 'Invalid saved Host address',
  'native.ui.enroll_client': 'Enroll this device as a Client',
  'native.ui.client_pairing_heading': 'Connect this Client to a Host',
  'native.ui.client_pairing_explanation':
      'Enter the Host address and the temporary single-use pairing code supplied by a Host administrator. The Host assigns the account and one exact company/branch scope.',
  'native.ui.client_role_is_not_permission':
      'CLIENT identifies this device role only. It grants no user permissions; access is determined by the Host-authenticated user identity.',
  'native.ui.client_pairing_https_only':
      'HTTPS is required. The Host certificate is verified by its SHA-256 fingerprint.',
  'native.ui.client_pairing_fingerprint':
      'Host TLS certificate SHA-256 fingerprint',
  'native.ui.client_pairing_fingerprint_help':
      'Copy the fingerprint from Host Settings. The certificate is checked before the one-time code is sent.',
  'native.ui.client_pairing_code': 'Temporary pairing code',
  'native.ui.client_pairing_single_use':
      'This code can be used once and expires after a short time.',
  'native.ui.client_pairing_enrolling': 'Enrolling Client…',
  'native.ui.client_pairing_success': 'Client enrolled',
  'native.ui.client_pairing_scope':
      'Host scope: company {companyId} · branch {branchId}',
  'native.ui.client_pairing_credential_expiry':
      'Device credential expires {timestamp}',
  'native.ui.client_pairing_success_details':
      'The device credential was stored securely. Sign-in and permissions continue to be checked by the Host.',
  'native.ui.client_pairing_failed_title': 'Enrollment did not complete',
  'native.ui.client_pairing_https_required':
      'Enter a valid HTTPS Host address. Certificate validation cannot be bypassed.',
  'native.ui.client_pairing_fingerprint_required':
      'Enter the Host TLS certificate SHA-256 fingerprint shown in Host Settings.',
  'native.ui.client_pairing_code_invalid':
      'Enter a valid pairing code supplied by the Host administrator.',
  'native.ui.client_pairing_code_expired':
      'The pairing code is invalid, expired, or already used. Ask the Host administrator for a new code.',
  'native.ui.client_pairing_rate_limited':
      'Too many pairing attempts were made. Wait before trying again.',
  'native.ui.client_pairing_device_registered':
      'This device is already registered. Contact the Host administrator if you need to enroll it again.',
  'native.ui.client_pairing_tls_failed':
      'The Host certificate could not be validated. Check the address and trusted certificate.',
  'native.ui.client_pairing_host_unreachable':
      'The Host could not be reached. Check the network and try again with a current pairing code.',
  'native.ui.client_pairing_version_mismatch':
      'This Host does not support the required pairing API version.',
  'native.ui.client_pairing_local_save_failed':
      'The Host accepted enrollment, but this device could not save it securely. Ask the Host administrator for a new pairing code before retrying.',
  'native.ui.client_pairing_failed':
      'The Host could not complete Client enrollment. Share the reference with a Host administrator if the problem continues.',
  'native.ui.done': 'Done',
  'native.ui.refresh_host_readiness': 'Refresh Host readiness',
  'native.ui.host_checks_status_permission':
      'The Host checks host.status.read for this exact branch on every request.',
  'native.ui.host_status_access_required': 'Host status access required',
  'native.ui.host_status_access_required_details':
      'This signed-in identity does not have host.status.read for the selected company and branch.',
  'native.ui.host_overall_state': 'Overall Host state: {state}',
  'native.ui.host_version_checked':
      'Host version {version} · checked {timestamp}',
  'native.ui.host_readiness_reason_code': 'Safe reason code: {code}',
  'native.ui.device_inventory_unavailable':
      'Device inventory is not part of this readiness summary',
  'native.ui.device_inventory_unavailable_details':
      'Open Host devices & pairing to review registered devices when your signed-in identity has the required permission.',
  'native.ui.host_devices': 'Host devices & pairing',
  'native.ui.refresh_devices': 'Refresh devices',
  'native.ui.device_scope_summary': 'Host device administration · exact scope',
  'native.ui.device_access_required':
      'Device administration permission required',
  'native.ui.device_access_required_details':
      'Ask the Host administrator to grant identity.devices.manage or identity.pairing.manage for this exact branch.',
  'native.ui.registered_devices': 'Registered devices',
  'native.ui.no_device_inventory': 'Device inventory has not loaded.',
  'native.ui.no_registered_devices':
      'No registered devices are visible in this branch.',
  'native.ui.generate_pairing_code': 'Generate Client pairing code',
  'native.ui.check_pairing_request_safely':
      'Check previous pairing request safely',
  'native.ui.pairing_replacement_after_expiry':
      'Replacement available after {timestamp}',
  'native.ui.pairing_target_help':
      'Enter the Host user ID that will use this Client. Pairing grants no additional permissions.',
  'native.ui.pairing_select_active_user':
      'Choose an active user in this exact Host branch. Pairing grants no additional permissions.',
  'native.ui.pairing_users_unavailable':
      'The scoped Host user list could not be loaded. Retry before creating a pairing code.',
  'native.ui.pairing_no_active_users':
      'There are no active Host users available in this branch.',
  'native.ui.pairing_target_user_id': 'Host user ID',
  'native.ui.pairing_pending_target': 'Pending pairing target',
  'native.ui.pairing_code_once':
      'Show this single-use code to the Client operator. It is visible only in this screen and expires soon.',
  'native.ui.create_trusted_scoped_pairing': 'Create trusted scoped pairing',
  'native.ui.trusted_scoped_pairing_help':
      'Use this on the Windows Host after the target user already has the requested permissions. Windows will ask a local administrator to approve only this exact branch and permission list.',
  'native.ui.trusted_pairing_review_title':
      'Review new Client permission ceiling',
  'native.ui.trusted_pairing_review_scope':
      'The new Client will be limited to tenant {tenantId}, company {companyId}, branch {branchId}.',
  'native.ui.trusted_pairing_permissions': 'Client permissions',
  'native.ui.trusted_pairing_permissions_help':
      'Enter only the business permissions this Client needs, separated by commas or new lines. Every permission must already be granted to the selected user directly or through a role.',
  'native.ui.trusted_pairing_permissions_invalid':
      'Enter one or more valid business permissions without duplicates.',
  'native.ui.trusted_pairing_uac_review':
      'A Windows administrator approval prompt follows. The Host independently checks current user grants and Recovery Authority before creating a five-minute, single-use pairing code.',
  'native.ui.review_and_continue': 'Review and continue',
  'native.ui.trusted_pairing_permission_ceiling':
      'This Client credential ceiling contains only: {permissions}',
  'native.ui.trusted_pairing_device_note':
      'Enrollment creates a new Client device identity. Existing devices and credentials remain active until you explicitly revoke them.',
  'native.ui.trusted_pairing_operator_permission_denied':
      'The signed-in Host credential must include identity.pairing.manage for this exact branch, and the selected user must already have every requested permission. Ask a Host identity manager to check both grants and this credential ceiling.',
  'native.ui.trusted_pairing_code_unavailable':
      'A trusted pairing may already have been created for this user and branch. Its one-time code cannot be recovered. Wait five minutes before requesting a replacement.',
  'native.ui.trusted_pairing_outcome_unknown':
      'The Host may have created the pairing, but its one-time code was not received. Wait five minutes before requesting another code for this user and branch.',
  'native.ui.permission_denied_user_grant':
      'This Host user does not currently have extension.package.read for this exact branch, either directly or through a role. Grant it first, then create a scoped Client pairing.',
  'native.ui.permission_denied_credential_ceiling':
      'This Host user has extension.package.read, but this Client credential ceiling does not include it. On the Windows Host, create a trusted scoped pairing for extension.package.read and enroll a new Client.',
  'native.ui.permission_denied_credential_scope':
      'This Client credential is not scoped to the requested company and branch. Ask a Host operator to enroll a Client for the correct exact scope.',
  'native.ui.permission_denied_unclassified':
      'The Host could not safely classify this permission denial. Check the user grant, exact branch scope, and Client credential ceiling with a Host operator.',
  'native.ui.copy_pairing_code': 'Copy pairing code',
  'native.ui.copy_device_credential': 'Copy device credential',
  'native.ui.copied_to_clipboard': 'Copied to clipboard.',
  'native.ui.copy_to_clipboard_failed': 'Could not copy to clipboard.',
  'native.ui.pairing_code_expires': 'Expires {timestamp}',
  'native.ui.clear_code': 'Clear code',
  'native.ui.revoke_device_title': 'Revoke this device?',
  'native.ui.revoke_device_confirmation':
      'Revoke device {deviceId}? Its active credentials will stop working immediately.',
  'native.ui.revoke_device': 'Revoke device',
  'native.ui.rotate_credential_title': 'Rotate this device credential?',
  'native.ui.rotate_credential_confirmation':
      'Replace the active credential for {deviceId}? The old credential will stop working immediately. The new secret is shown once.',
  'native.ui.rotate_credential': 'Rotate credential',
  'native.ui.rotated_credential_once':
      'New device credential — copy it now; it will not be shown again.',
  'native.ui.device_credential_rotated_details':
      'Credential for {deviceId} expires {expires}. Provide it securely to that Client and clear this screen after transfer.',
  'native.ui.clear_credential': 'Clear credential',
  'native.ui.device_role_and_state': '{role} · {state}',
  'native.ui.device_registered': 'Registered',
  'native.ui.device_revoked': 'Revoked',
  'native.ui.device_registered_at': 'Registered {timestamp}',
  'native.ui.device_activity_unavailable':
      'Recent authenticated activity is not available; connection state is unknown.',
  'native.ui.device_last_authenticated': 'Last authenticated {timestamp}',
  'native.ui.no_device_credentials':
      'No credential records are visible in this scope.',
  'native.ui.device_credential_state':
      'Credential {id} · {state} · expires {expires}',
  'native.ui.credential_active': 'Active',
  'native.ui.credential_expired': 'Expired',
  'native.ui.credential_revoked': 'Revoked',
  'native.ui.credential_rotated': 'Rotated',
  'native.ui.credential_unknown': 'Unknown',
  'native.ui.device_action_failed': 'Host device operation failed',
  'native.ui.device_error_permission':
      'The Host denied this operation for the selected branch. Check the signed-in user permissions and scope.',
  'native.ui.device_error_network':
      'The Host could not be reached or did not respond in time. Check the network and Host service, then retry.',
  'native.ui.device_error_tls':
      'The Host TLS identity could not be verified. Check the address and trusted certificate; do not bypass validation.',
  'native.ui.device_error_authentication':
      'The saved Host credential is missing or no longer valid. Reconnect or ask an administrator to review device access.',
  'native.ui.device_error_target':
      'The selected Host user is unavailable in this scope. Check the user ID and branch access.',
  'native.ui.device_error_rate_limit':
      'The Host has temporarily limited pairing requests. Wait, then retry.',
  'native.ui.device_error_not_found':
      'The device is no longer available in this branch. Refresh the inventory.',
  'native.ui.device_error_generic':
      'The Host could not complete the operation. Retry and share the correlation reference with an administrator.',
  'native.ui.safe_error_code': 'Error code: {code}',
  'native.ui.host_readiness_failed': 'Could not check Host readiness',
  'native.ui.host_status_denied':
      'The Host denied access to readiness for this scope.',
  'native.ui.host_readiness_failed_details':
      'The Host could not return a valid readiness summary. Retry and share the reference with a Host administrator if the problem continues.',
  'native.ui.host_component_api': 'Authenticated Host API',
  'native.ui.host_component_database': 'PostgreSQL connection',
  'native.ui.host_component_schema': 'Database schema and runtime profile',
  'native.ui.host_component_recovery': 'Recovery Authority',
  'native.ui.host_api_ready_guidance':
      'The Host accepted this authenticated readiness check.',
  'native.ui.host_database_ready_guidance':
      'The Host confirmed its database connection.',
  'native.ui.host_schema_ready_guidance':
      'The Host confirmed its approved schema and runtime profile.',
  'native.ui.host_recovery_ready_guidance':
      'Recovery admission is ready for Host operations.',
  'native.ui.host_component_degraded_guidance':
      'This component reports degraded readiness. Some Host operations may need attention.',
  'native.ui.host_recovery_blocked_guidance':
      'Recovery admission is blocked. Contact a Host administrator before retrying protected operations.',
  'native.ui.host_component_blocked_guidance':
      'This component is blocked. Review the readiness code with a Host administrator.',
  'native.ui.host_component_not_configured':
      'This Host component has not been configured.',
  'native.ui.host_component_unknown':
      'The Host could not determine this component state.',
  'native.ui.host_api_unavailable_guidance':
      'The Host could not confirm API readiness. Check the Host service and retry.',
  'native.ui.host_database_unavailable_guidance':
      'The Host could not confirm the PostgreSQL connection. Check the Host database service and retry.',
  'native.ui.host_schema_unavailable_guidance':
      'The Host could not confirm the approved schema or runtime profile. Ask a Host administrator to review migrations and database setup.',
  'native.ui.host_recovery_unavailable_guidance':
      'The Host could not confirm Recovery Authority readiness. Ask a Host administrator to review recovery configuration.',
  'native.ui.host_users': 'Host users',
  'native.ui.create_user': 'Create user',
  'native.ui.actor_id': 'User ID',
  'native.ui.user_active': 'Active',
  'native.ui.user_disabled_state': 'Disabled',
  'native.ui.user_actions': 'User actions',
  'native.ui.direct_permissions': 'Direct permissions',
  'native.ui.no_direct_permissions': 'No direct permissions',
  'native.ui.role_assignments': 'Role assignments',
  'native.ui.no_role_assignments': 'No role assignments in this scope',
  'native.ui.grant_permission': 'Grant permission',
  'native.ui.revoke_permission': 'Revoke permission',
  'native.ui.disable_user': 'Disable user',
  'native.ui.disable_user_confirmation':
      'Disable user {displayName} in this Host scope? Login will be suspended. Existing permissions and unrevoked credentials are preserved and may become active again if the user is re-enabled.',
  'native.ui.enable_user': 'Enable user',
  'native.ui.enable_user_confirmation':
      'Re-enable user {displayName} in this Host scope? Existing permissions and unrevoked, unexpired credentials will work again. Revoke compromised device credentials separately.',
  'native.ui.refresh_users': 'Refresh users',
  'native.ui.users_scope_summary': 'Host tenant: {tenantId}',
  'native.ui.host_checks_user_management_permission':
      'The Host checks identity.users.manage for this exact branch on every request.',
  'native.ui.user_access_required': 'User-management access required',
  'native.ui.user_access_required_details':
      'This signed-in identity does not have identity.users.manage for the selected company and branch.',
  'native.ui.no_host_users': 'No users are registered in this Host scope.',
  'native.ui.could_not_load_host_users': 'Could not load Host users',
  'native.ui.user_change_not_confirmed': 'User change was not confirmed',
  'native.ui.user_change_confirmed_refresh_failed':
      'The Host confirmed the change. Retry the list refresh to see the latest users.',
  'native.ui.host_user_read_unreachable': 'The Host could not be reached.',
  'native.ui.user_created_without_permissions':
      'User created without direct permissions or role assignments.',
  'native.ui.legacy_identity_reference': 'Legacy identity {number}',
  'native.ui.user_created_with_id': 'User created. Generated ID: {actorId}',
  'native.ui.generated_user_id': 'Generated user ID: {actorId}',
  'native.ui.user_permission_granted':
      'Host granted this user permission. Existing device credentials remain limited to their original ceilings. Use Host devices & pairing to create a trusted scoped pairing for a new Client.',
  'native.ui.user_permission_revoked': 'Permission revoked by Host.',
  'native.ui.user_disabled': 'Host disabled the user.',
  'native.ui.user_enabled': 'Host enabled the user.',
  'native.ui.recent_user_activity': 'Recent administrative activity',
  'native.ui.no_recent_user_activity': 'No recent activity is available.',
  'native.ui.audit_activity_load_failed':
      'Could not load recent administrative activity',
  'native.ui.audit_event_summary':
      'User {subjectId} · Operator {operator} · {timestamp}',
  'native.ui.audit_user_created': 'User created',
  'native.ui.audit_user_disabled': 'User disabled',
  'native.ui.audit_user_enabled': 'User enabled',
  'native.ui.audit_permission_granted': 'Permission granted',
  'native.ui.audit_permission_revoked': 'Permission revoked',
  'native.ui.audit_role_created': 'Role created',
  'native.ui.audit_role_renamed': 'Role renamed',
  'native.ui.audit_role_deleted': 'Role deleted',
  'native.ui.audit_role_permission_granted': 'Role permission granted',
  'native.ui.audit_role_permission_revoked': 'Role permission revoked',
  'native.ui.audit_role_assigned': 'Role assigned',
  'native.ui.audit_role_unassigned': 'Role unassigned',
  'native.ui.audit_other_administration': 'Administrative activity',
  'native.ui.enter_actor_id': 'Enter a user ID.',
  'native.ui.enter_display_name': 'Enter a display name.',
  'native.ui.permission_not_grantable_to_users':
      'Enter a valid non-management permission key. Identity, Host, system, security and recovery permissions cannot be granted here.',
  'native.ui.new_user_is_unprivileged':
      'The new user starts with no permissions or roles.',
  'native.ui.user_management_denied_by_host':
      'The Host denied this user-management request.',
  'native.ui.host_credential_unavailable':
      'A valid Host credential is not available on this device.',
  'native.ui.host_not_reachable':
      'The Host could not be reached. Your account changes were not confirmed.',
  'native.ui.host_tls_validation_failed':
      'The Host TLS certificate could not be validated. Check the Host address and certificate.',
  'native.ui.host_api_version_not_supported':
      'This Host does not support the required management API version.',
  'native.ui.host_user_operation_failed':
      'The Host could not complete the user-management request.',
  'native.ui.correlation_reference': 'Reference: {correlationId}',
  'native.ui.a_doctype_defines_the_fields_relationships_validation_and_permissions_fo':
      'A record type defines the fields, relationships, validation and permissions for a kind of record.',
  'native.ui.a_saved_record_could_not_enter_the_host_queue':
      'A saved record could not enter the Host queue',
  'native.ui.add_a_doctype_to_define_permission_keys':
      'Add a record type to define permission keys.',
  'native.ui.add_a_field_to_the_new_schema_first':
      'Add a field to the new schema first.',
  'native.ui.form_sections': 'Form sections',
  'native.ui.add_section': 'Add section',
  'native.ui.section_id': 'Section ID',
  'native.ui.section_label': 'Section label',
  'native.ui.create_section': 'Create section',
  'native.ui.move_section_up': 'Move section up',
  'native.ui.move_section_down': 'Move section down',
  'native.ui.remove_section': 'Remove section',
  'native.ui.invalid_section_id_or_label':
      'Enter a unique section ID and a label of 1 to 120 characters.',
  'native.ui.choose_a_page_icon': 'Choose a page icon',
  'native.ui.choose_at_least_one_form_field':
      'Choose at least one generated form field.',
  'native.ui.choose_icon': 'Choose icon',
  'native.ui.every_form_section_needs_a_field':
      'Every form section must contain at least one field.',
  'native.ui.assign_each_form_field_to_a_section':
      'Assign every generated form field to exactly one section.',
  'native.ui.add_default': 'Add default',
  'native.ui.add_doctype': 'Add record type',
  'native.ui.add_one_field_before_saving_record_type':
      'Add at least one field to the record type.',
  'native.ui.add_field': 'Add field',
  'native.ui.add_custom_field': 'Add custom field',
  'native.ui.move_custom_field_up': 'Move custom field up',
  'native.ui.move_custom_field_down': 'Move custom field down',
  'native.ui.add_field_rename': 'Add field rename',
  'native.ui.add_fields_to_configure_this_layout':
      'Add fields to configure this layout.',
  'native.ui.add_permission': 'Add permission',
  'native.ui.add_report': 'Add report',
  'native.ui.add_print_format': 'Add print format',
  'native.ui.add_field_block': 'Add field block',
  'native.ui.add_table_block': 'Add table block',
  'native.ui.add_page_break': 'Add page break',
  'native.ui.add_print_content_block': 'Add at least one field or table block.',
  'native.ui.a4': 'A4',
  'native.ui.letter': 'Letter',
  'native.ui.page_size': 'Page size',
  'native.ui.orientation': 'Orientation',
  'native.ui.portrait': 'Portrait',
  'native.ui.landscape': 'Landscape',
  'native.ui.field_block': 'Field to add',
  'native.ui.child_table_block': 'Child table to add',
  'native.ui.page_break': 'Page break',
  'native.ui.table': 'Table',
  'native.ui.field': 'Field',
  'native.ui.remove_block': 'Remove block',
  'native.ui.print_formats': 'Print formats',
  'native.ui.no_print_formats_yet': 'No print formats yet',
  'native.ui.print_formats_use_authorized_record_fields':
      'Print layouts use reviewed fields and only records freshly authorized by the Host.',
  'native.ui.create_print_format': 'Create print format',
  'native.ui.print_format_id': 'Print format ID',
  'native.ui.enter_valid_print_format_id':
      'Enter a lowercase ID using letters, numbers and underscores.',
  'native.ui.print_format_label': 'Print format label',
  'native.ui.enter_print_format_label': 'Enter a print format label.',
  'native.ui.save_print_format': 'Save print format',
  'native.ui.print_record': 'Print record',
  'native.ui.choose_print_format': 'Choose a print format',
  'native.ui.printing_requires_host_accepted_current_record':
      'Printing requires a Host-accepted record with no pending command.',
  'native.ui.print_failed': 'The authorized record could not be printed.',
  'native.ui.print_font_unavailable':
      'A required local font is unavailable; no PDF was created.',
  'native.ui.save_pdf': 'Save PDF',
  'native.ui.pdf_saved': 'Authorized PDF saved in Documents/Ventio/Reports.',
  'native.ui.print': 'Print',
  'native.ui.add_step': 'Add step',
  'native.ui.add_the_first_field': 'Add the first field',
  'native.ui.adds_a_host_grant_required_to_create_or_change_this_field':
      'Adds a Host grant required to create or change this field.',
  'native.ui.adds_a_host_grant_required_to_receive_this_field':
      'Adds a Host grant required to receive this field.',
  'native.ui.applied_only_when_the_saved_value_is_missing_or_null':
      'Applied only when the saved value is missing or null.',
  'native.ui.approved_extensions': 'Approved extensions',
  'native.ui.ascending': 'Ascending',
  'native.ui.asset': 'Asset',
  'native.ui.assign_role': 'Assign role',
  'native.ui.assign_user': 'Assign user',
  'native.ui.branch_roles': 'Branch roles',
  'native.ui.build_an_extension': 'Build an application',
  'native.ui.cancel': 'Cancel',
  'native.ui.choice_list': 'Choice list',
  'native.ui.choice_values': 'Choice values',
  'native.ui.choose_and_order_fields_shown_on_create_and_edit_forms_required_fields_s':
      'Choose and order fields shown on create and edit forms. Required fields stay visible.',
  'native.ui.choose_and_order_fields_shown_when_a_saved_record_is_opened_this_affects':
      'Choose and order fields shown when a saved record is opened. This affects presentation only; it does not restrict access to field values.',
  'native.ui.choose_host_scope': 'Choose Host scope',
  'native.ui.cached_records_hidden_until_authorized':
      'Cached rows are hidden until a Host-authorized query succeeds. Local records and pending commands have not been deleted.',
  'native.ui.choose_visible_columns_and_their_order_in_generated_lists':
      'Choose visible columns and their order in generated lists.',
  'native.ui.choose_which_local_record_operations_this_doctype_supports_permission_ke':
      'Choose which local record operations this DocType supports. Permission keys are namespaced to this extension. These declarations do not grant user access; a Host administrator must grant each operation for an exact scope.',
  'native.ui.close': 'Close',
  'native.ui.discard_changes': 'Discard changes',
  'native.ui.com_example_asset_register': 'com.example.asset_register',
  'native.ui.connect_to_host': 'Connect to Host',
  'native.ui.contains': 'Contains',
  'native.ui.continue_with_selected_values': 'Continue with selected values',
  'native.ui.copy_package_json': 'Copy package JSON',
  'native.ui.could_not_load_host_roles': 'Could not load Host roles',
  'native.ui.create_a_local_draft_add_one_or_more_doctypes_then_preview_the_screens_g':
      'Create an application draft, add one or more record types, then preview the screens before activating it.',
  'native.ui.create_a_record_on_this_device_or_change_your_search_and_filters':
      'Create a record on this device or change your search and filters.',
  'native.ui.create_another_extension_to_add_a_dependency':
      'Create another application to add a dependency.',
  'native.ui.create_requests_offline_a_local_save_is_provisional_and_is_not_host_appr':
      'Create requests offline. A local save is provisional and is not Host approval.',
  'native.ui.create_role': 'Create role',
  'native.ui.create_your_first_extension': 'Create your first application',
  'native.ui.customer_name': 'Customer name',
  'native.ui.data_migration': 'Data migration',
  'native.ui.data_type': 'Data type',
  'native.ui.date': 'Date',
  'native.ui.date_and_time': 'Date and time',
  'native.ui.decimal': 'Decimal',
  'native.ui.declarative_extension_package': 'Application package',
  'native.ui.declared_record_operations': 'Declared record operations',
  'native.ui.define_reusable_records_fields_relationships_and_screens_without_adding':
      'Define reusable records, fields, relationships and screens without adding a page to the Flutter app.',
  'native.ui.delete': 'Delete',
  'native.ui.delete_role': 'Delete role?',
  'native.ui.delete_role_ac18d11a': 'Delete role',
  'native.ui.dependencies': 'Dependencies',
  'native.ui.description': 'Description',
  'native.ui.details_page_fields': 'Details page fields',
  'native.ui.device_lifecycle': 'Device lifecycle',
  'native.ui.dependency_preview': 'Dependency preview',
  'native.ui.dependency_preview_blocked':
      'Resolve the listed dependency issues before activation.',
  'native.ui.dependency_preview_ready':
      'Ready for local activation in this order:',
  'native.ui.device_local_extension_copy': 'Application on this device',
  'native.ui.device_model': 'Device model',
  'native.ui.discard_local_edits_and_use_host_version':
      'Discard local edits and use Host version',
  'native.ui.disconnect': 'Disconnect',
  'native.ui.disconnect_host': 'Disconnect Host',
  'native.ui.disconnect_this_device_from_host':
      'Disconnect this device from Host?',
  'native.ui.display_name': 'Display name',
  'native.ui.doctype_definitions_are_validated_metadata_they_cannot_contain_sql_scrip':
      'Record types are configuration only. They cannot contain SQL, scripts, or downloaded executable code.',
  'native.ui.doctype_id': 'Record type ID',
  'native.ui.doctypes_summary': 'Record types: {names}',
  'native.ui.enter_record_type_id_before_adding_fields':
      'Enter a record type ID before adding fields.',
  'native.ui.enter_record_type_id_before_adding_component':
      'Enter a record type ID before adding a page component.',
  'native.ui.tenant_summary': 'Tenant: {tenantId}',
  'native.ui.edit_document': 'Edit {label}',
  'native.ui.decimal_precision_summary': 'precision {precision}',
  'native.ui.new_document': 'New {label}',
  'native.ui.enter_number': 'Enter a number.',
  'native.ui.enter_finite_number': 'Enter a finite number.',
  'native.ui.enter_valid_date': 'Enter a valid date in YYYY-MM-DD format.',
  'native.ui.enter_valid_datetime':
      'Enter an ISO date and time with a time-zone offset.',
  'native.ui.enter_whole_number': 'Enter a whole number.',
  'native.ui.select_field': 'Select {label}.',
  'native.ui.enter_field': 'Enter {label}.',
  'native.ui.enter_page_title': 'Enter a page title.',
  'native.ui.use_120_characters_or_fewer': 'Use 120 characters or fewer.',
  'native.ui.enter_navigation_order': 'Enter an order from 0 to 10000.',
  'native.ui.minimum_must_not_exceed_maximum':
      'Minimum must not exceed the maximum.',
  'native.ui.maximum_must_not_be_below_minimum':
      'Maximum must not be below the minimum.',
  'native.ui.enter_length_bound': 'Enter a number from 1 to 65,535.',
  'native.ui.minimum_length_must_not_exceed_maximum':
      'Minimum length must not exceed the maximum.',
  'native.ui.maximum_length_must_not_be_below_minimum':
      'Maximum length must not be below the minimum.',
  'native.ui.add_at_least_one_choice': 'Add at least one choice.',
  'native.ui.choice_values_must_be_unique': 'Choice values must be unique.',
  'native.ui.use_lowercase_stable_choice_ids':
      'Use lowercase stable IDs, such as in_use.',
  'native.ui.enter_semantic_version': 'Enter a semantic version such as 0.1.1.',
  'native.ui.version_cannot_move_backwards': 'Version cannot move backwards.',
  'native.ui.related_reference_scope':
      'Related {doctype} in the current local scope',
  'native.ui.related_to': 'Related to {referenceTo}',
  'native.ui.maximum_characters': 'Maximum {maxLength} characters',
  'native.ui.field_card_summary': '{detail} · {requiredness}',
  'native.ui.select_related_record': 'Select a related {doctype} record.',
  'native.ui.too_short': 'Enter at least {minLength} characters.',
  'native.ui.too_long': 'Enter no more than {maxLength} characters.',
  'native.ui.rename_role_title': 'Rename {roleId}',
  'native.ui.no_description': 'No description.',
  'native.ui.operational_doctype': '{label} · operational record type',
  'native.ui.required': 'Required',
  'native.ui.fields_count': 'Fields ({count})',
  'native.ui.saving': 'Saving…',
  'native.ui.save_locally': 'Save locally',
  'native.ui.remove_role_from_actor': 'Remove role from {actorId}',
  'native.ui.scope_identifiers': '{companyId} / {branchId}',
  'native.ui.host_snapshot_revision': 'Host snapshot revision {revision}',
  'native.ui.host_request_failed': 'Host request failed.',
  'native.ui.role_permission_denied':
      'This credential needs a direct identity.roles.manage grant for this branch.',
  'native.ui.persistent_identity_required':
      'Connect a persistent Host identity.',
  'native.ui.role_already_exists': 'A role with that ID already exists.',
  'native.ui.role_not_found': 'The role no longer exists on Host.',
  'native.ui.role_has_assignments':
      'Remove all branch assignments before deleting this role.',
  'native.ui.role_change_rejected':
      'Host rejected the change. Check the role and user IDs, then try again.',
  'native.ui.invalid_role_change': 'Host rejected the role details.',
  'native.ui.host_unreachable':
      'Host is unreachable. Try again when connected.',
  'native.ui.host_request_timeout':
      'Host did not respond before the request deadline.',
  'native.ui.device_error_pairing_unknown':
      'The Host may have created the pairing, but the one-time code was not received. Retry only with the same request reference. If Host already accepted it, the code cannot be recovered.',
  'native.ui.device_error_pairing_code_unavailable':
      'This pairing request was already accepted. Its one-time code cannot be recovered; wait at least five minutes from this response before issuing a replacement.',
  'native.ui.device_error_pairing_database':
      'The Host database could not be reached before pairing began. Check Host readiness and retry with the same request reference.',
  'native.ui.device_error_pairing_api_unsupported':
      'This Host does not support the safe pairing request protocol. Update the Host before generating Client pairing codes.',
  'native.ui.device_error_local_pairing_state':
      'Ventio could not safely save the pending pairing reference on this device. No pairing request was sent.',
  'native.ui.device_error_recovery_authority':
      'Recovery Authority could not safely admit this request. Check Host readiness before trying again.',
  'native.ui.device_error_recovery_authority_busy':
      'Recovery Authority is processing another protected operation. Retry with the same request reference.',
  'native.ui.diagnostics.pairing_request': 'Client pairing request status',
  'native.ui.host_request_failed_with_code': 'Host request failed ({code}).',
  'native.ui.host_package_request_failed':
      'The Host could not load its approved package registry. Check Host readiness and ask a Host operator to review the safe error code {code}.',
  'native.ui.extension_review_submission':
      '{displayName}\n{moduleId} · {version}\n\nThis sends declarative metadata to the selected Host. It remains a candidate until a trusted Host operator reviews and approves it.',
  'native.ui.remove_field_confirmation':
      'Removing {fieldId} may be rejected if the saved schema already uses it. Existing records are preserved.',
  'native.ui.move_field_up': 'Move {label} up',
  'native.ui.move_field_down': 'Move {label} down',
  'native.ui.extension_module_version': '{moduleId} · v{version}',
  'native.ui.long_text': 'Long text',
  'native.ui.child_table': 'Child table',
  'native.ui.child_doctype': 'Child record type',
  'native.ui.child_doctype_id': 'Child record type ID',
  'native.ui.child_doctype_label': 'Child record type label',
  'native.ui.add_child_field': 'Add child field',
  'native.ui.save_child_doctype': 'Save child record type',
  'native.ui.configure_child_doctype': 'Configure child record type',
  'native.ui.edit_child_doctype': 'Edit child record type · {name}',
  'native.ui.child_field_uses_parent_table_access':
      'This field inherits the parent table field’s permissions and scope.',
  'native.ui.child_fields_inherit_parent_table_access':
      'Child fields inherit the parent table field’s permissions and scope. Nested tables are not supported.',
  'native.ui.enter_child_doctype_name_first':
      'Enter a valid child record type ID before adding fields.',
  'native.ui.child_doctype_field_limit':
      'A child record type can contain at most 50 fields.',
  'native.ui.child_field_ids_unique': 'Child field IDs must be unique.',
  'native.ui.invalid_child_field_schema':
      'The child field definition is invalid. Check its type and constraints.',
  'native.ui.add_child_doctype_field':
      'Add at least one field to the child record type.',
  'native.ui.invalid_child_doctype':
      'The child record type definition is invalid. Review its fields.',
  'native.ui.invalid_child_doctype_id':
      'Use a stable ID starting with a capital letter.',
  'native.ui.enter_child_doctype_label': 'Enter a child record type label.',
  'native.ui.select_a_doctype': 'Select a record type.',
  'native.ui.table_json_help':
      'Enter a JSON array of flat row objects (up to 500 rows).',
  'native.ui.table_json_error':
      'Enter a valid JSON array of non-empty row objects, with no nested values and no more than 500 rows.',
  'native.ui.add_child_row': 'Add row',
  'native.ui.child_row_count': '{count} rows',
  'native.ui.local_record_group_count': '{count} records',
  'native.ui.grid_group_single_record': '1 record',
  'native.ui.grid_group_page_count': '{shown} of {count} records on this page',
  'native.ui.grid_expand_group': 'Expand group',
  'native.ui.grid_collapse_group': 'Collapse group',
  'native.ui.grid_group_selection_hint': 'Clear selected records before collapsing this group',
  'native.ui.empty_text_value': 'Empty text value',
  'native.ui.no_child_rows': 'No rows yet.',
  'native.ui.row_number': '#',
  'native.ui.row_actions': 'Row actions',
  'native.ui.move_row_up': 'Move row up',
  'native.ui.move_row_down': 'Move row down',
  'native.ui.remove_child_row': 'Remove row',
  'native.ui.child_row_field_invalid': 'Check the value for {label}.',
  'native.ui.field_description': 'Field description',
  'native.ui.description_too_long':
      'Keep the description under 500 characters.',
  'native.ui.read_only': 'Read only',
  'native.ui.field_default': 'Default value',
  'native.ui.use_current_date': 'Use current date',
  'native.ui.current_date_default_created_once':
      'Set once when a new record or row is created.',
  'native.ui.precision': 'Decimal places',
  'native.ui.precision_error': 'Enter a number from 0 to 9.',
  'native.ui.precision_required': 'Enter decimal places from 0 to 9.',
  'native.ui.select_boolean_value': 'Select true, false, or not set.',
  'native.ui.calculation': 'Calculated value',
  'native.ui.no_calculation': 'No calculation',
  'native.ui.multiply_fields': 'Multiply two row fields',
  'native.ui.sum_child_rows': 'Sum a child row field',
  'native.ui.calculation_left_field': 'First number field',
  'native.ui.calculation_right_field': 'Second number field',
  'native.ui.calculation_table': 'Child table',
  'native.ui.calculation_value': 'Child number field to sum',
  'native.ui.complete_calculation': 'Complete the calculation fields.',
  'native.ui.expression_calculation': 'Typed expression',
  'native.ui.expression_rounding': 'Target rounding',
  'native.ui.expression_round_exact': 'Reject inexact results',
  'native.ui.expression_round_nearest': 'Nearest, ties away from zero',
  'native.ui.expression_operator': 'Expression step',
  'native.ui.expression_literal': 'Number',
  'native.ui.expression_literal_help':
      'Enter a base-10 number without exponent notation.',
  'native.ui.invalid_expression_literal':
      'Enter a canonical decimal number with up to 30 integer and 18 fractional digits.',
  'native.ui.expression_field': 'Field',
  'native.ui.expression_field_required': 'Choose a field for this expression.',
  'native.ui.expression_add': 'Add numbers',
  'native.ui.expression_subtract': 'Subtract numbers',
  'native.ui.expression_multiply': 'Multiply numbers',
  'native.ui.expression_divide': 'Divide numbers',
  'native.ui.expression_equal': 'Numbers are equal',
  'native.ui.expression_not_equal': 'Numbers are different',
  'native.ui.expression_less_than': 'First number is less than second',
  'native.ui.expression_less_than_or_equal':
      'First number is at most the second',
  'native.ui.expression_greater_than': 'First number is greater than second',
  'native.ui.expression_greater_than_or_equal':
      'First number is at least the second',
  'native.ui.expression_and': 'All conditions are true',
  'native.ui.expression_or': 'Any condition is true',
  'native.ui.expression_not': 'Condition is false',
  'native.ui.expression_if': 'Choose a value by condition',
  'native.ui.expression_sum_rows': 'Sum a child row expression',
  'native.ui.expression_left_operand': 'First input',
  'native.ui.expression_right_operand': 'Second input',
  'native.ui.expression_boolean_operand': 'Boolean input',
  'native.ui.expression_condition': 'Condition',
  'native.ui.expression_then': 'If true',
  'native.ui.expression_else': 'If false',
  'native.ui.expression_table': 'Rows from child table',
  'native.ui.expression_table_required': 'Choose a child table.',
  'native.ui.expression_sum_value': 'Number to add for each row',
  'native.ui.expression_add_term': 'Add condition',
  'native.ui.expression_remove_term': 'Remove condition',
  'native.ui.invalid_calculation_expression':
      'The calculated field expression has an invalid shape, type, or field binding.',
  'native.ui.invalid_field_default':
      'Enter a default that matches this field type and its constraints.',
  'native.ui.decimal_precision':
      'Enter a value with no more than {precision} decimal places.',
  'native.ui.removal_requires_no_data_or_pending_commands':
      'Removal requires no local records or unresolved Host commands. Other extensions must not depend on this module.',
  'native.ui.remove_blocked_pending_commands':
      'Resolve this extension’s queued Host commands before removing it.',
  'native.ui.command_id': 'Command {commandId}',
  'native.ui.saved_count': '{count} saved',
  'native.ui.host_resolved_commands':
      'Host resolved {count} queued command(s).',
  'native.ui.host_sync_stopped':
      'Host synchronization failed. Pending work remains saved locally.',
  'native.ui.sync_failed_message':
      'Host synchronization failed ({code}). Pending operations remain saved locally. Reference: {correlationId}',
  'native.ui.synchronization': 'Synchronization',
  'native.ui.refresh_sync_status': 'Refresh synchronization status',
  'native.ui.sync_queue_unavailable':
      'The local synchronization queue could not be read. Retry to check it again.',
  'native.ui.sync_attempt_failed':
      'The sync attempt did not complete. Pending operations remain saved locally; check the connection and retry.',
  'native.ui.sync_status_unavailable': 'Synchronization status unavailable',
  'native.ui.sync_queue_empty': 'No queued operations',
  'native.ui.sync_queue_empty_details':
      'New offline operations will appear here and remain saved until the Host responds.',
  'native.ui.sync_recent_limit': 'Showing the latest 1,000 operations.',
  'native.ui.sync_overview_title': 'Synchronization status',
  'native.ui.retry_pending_sync': 'Retry pending',
  'native.ui.sync_offline_explanation':
      'No authenticated Host connection is configured. Local operations remain saved on this device.',
  'native.ui.sync_host_retry_explanation':
      'Only a stored Host receipt counts as confirmed. Retry sends the same durable command IDs.',
  'native.ui.sync_pending_count': 'Pending: {count}',
  'native.ui.sync_retry_count': 'Retry later: {count}',
  'native.ui.sync_confirmed_count': 'Host confirmed: {count}',
  'native.ui.sync_rejected_count': 'Rejected: {count}',
  'native.ui.sync_conflict_count': 'Conflicts: {count}',
  'native.ui.sync_no_host_attempt': 'No Host synchronization attempt recorded.',
  'native.ui.sync_latest_attempt': 'Latest attempt: {timestamp}',
  'native.ui.sync_operation': 'Queued operation',
  'native.ui.sync_status_line': '{status} · {attempts} attempt(s)',
  'native.ui.sync_command_reference': 'Command reference: {commandId}',
  'native.ui.sync_created_at': 'Created: {timestamp}',
  'native.ui.sync_updated_at': 'Updated: {timestamp}',
  'native.ui.sync_attempted_at': 'Last attempt: {timestamp}',
  'native.ui.sync_host_reason': 'Host reason code: {code}',
  'native.ui.sync_host_reason_guidance':
      'Review this Host result and correct the operation before retrying.',
  'native.ui.sync_fixture_not_confirmation':
      'A local test response is saved. It is not a Host confirmation.',
  'native.ui.sync_confirmed': 'Confirmed by Host',
  'native.ui.sync_pending_status': 'Pending on this device',
  'native.ui.sync_unconfirmed_status': 'Waiting for a Host receipt',
  'native.ui.sync_rejected': 'Rejected by Host',
  'native.ui.sync_conflict': 'Conflict reported by Host',
  'native.ui.sync_retry_later': 'Host requested retry later',
  'native.ui.sync_failure_code': 'Safe error code: {code}',
  'native.ui.sync_failure_reference': 'Reference: {correlationId}',
  'native.diagnostics.host_sync_failed': 'Host synchronization failed',
  'native.diagnostics.host_setup_failed': 'Host setup failed',
  'native.ui.local_host_revision':
      'Local revision {localRevision} · Host revision {hostRevision} · {syncState}',
  'native.ui.local_value': 'Local · {value}',
  'native.ui.host_value': 'Host · {value}',
  'native.ui.more_fields': '+{count} more',
  'native.ui.record_label': 'Record label: {label}',
  'native.ui.saved_attempts':
      'Saved on this device · {count} fixture/transport attempts',
  'native.ui.fixture_status':
      'Fixture response: {status}. This is simulated and is not Host confirmation.',
  'native.ui.delete_role_confirmation':
      'Delete {roleName}? Host only allows deletion after all branch assignments have been removed.',
  'native.ui.host_tenant_summary': 'Host · {tenantId}',
  'native.ui.role_access_summary':
      '{roleId} · {permissionCount} permissions · {userCount} users in this branch',
  'native.ui.details_for_doctype': '{label} details',
  'native.ui.delete_record': 'Delete record',
  'native.ui.confirm_delete_record':
      'This record will be removed from lists. Shared records are sent to the Host for safe deletion.',
  'native.ui.delete_record_failed':
      'The record could not be queued for deletion. Try again after resolving pending changes.',
  'native.ui.choose_conflict_values':
      'Choose which value to keep for each field. Saving the merge creates a new command against Host revision {revision}; the Host will validate it again.',
  'native.ui.extension': 'Application',
  'native.ui.application_status_active': 'Active',
  'native.ui.application_status_disabled': 'Disabled',
  'native.ui.application_status_draft': 'Draft',
  'native.ui.application_version': 'Version {version}',
  'native.ui.application_studio': 'Application Studio',
  'native.ui.application_studio_description':
      'Create, import, and manage applications on this device.',
  'native.ui.builder_section_basic': 'Basic',
  'native.ui.builder_section_fields': 'Fields',
  'native.ui.builder_section_advanced': 'Advanced',
  'native.ui.builder_section_page_layout': 'Page and form layout',
  'native.ui.create_doctype': 'Create record type',
  'native.ui.basic_configuration': 'Basic configuration',
  'native.ui.advanced_configuration': 'Advanced configuration',
  'native.ui.advanced_configuration_help':
      'Optional rules, relationships, numbering, and specialized settings.',
  'native.ui.applications_could_not_be_loaded':
      'Applications could not be loaded',
  'native.ui.start_with_an_application': 'Start with an application',
  'native.ui.create_a_local_application_draft_then_preview_its_pages':
      'Create a local application draft, add record types, then preview its pages.',
  'native.ui.create_your_first_application': 'Create your first application',
  'native.ui.application_ready_active_title': 'Application is active',
  'native.ui.application_ready_draft_title': 'Get your application ready',
  'native.ui.application_ready_active_body':
      'Open a records page to start working.',
  'native.ui.application_ready_empty_body':
      'Add your first record type to define the information you need.',
  'native.ui.application_ready_activate_body':
      'Activate the application to use its pages and save records.',
  'native.ui.application_ready_dependencies_body':
      'Resolve the dependency issues below before activation.',
  'native.ui.application_open_doctype': 'Open {label}',
  'native.ui.application_add_first_doctype': 'Add first record type',
  'native.ui.application_activate': 'Activate application',
  'native.ui.application_lifecycle_active_body':
      'Pages are active on this device. Disabling keeps the application and its records here.',
  'native.ui.application_lifecycle_draft_body':
      'Activate this draft to use its forms and records on this device.',
  'native.ui.application_disable_on_device': 'Disable on device',
  'native.ui.application_activate_on_device': 'Activate on device',
  'native.ui.application_pages': 'Application pages',
  'native.ui.preview_ready_title': 'Ready to preview',
  'native.ui.preview_review_title': 'Review required before activation',
  'native.ui.preview_ready_summary':
      '{pageCount} pages · {dependencyCount} dependency issues · {migrationCount} migration warnings',
  'native.ui.preview_technical_details': 'Advanced technical details',
  'native.ui.layout_component_container': 'Container',
  'native.ui.layout_component_section': 'Section',
  'native.ui.layout_component_list': 'Record list',
  'native.ui.layout_component_form': 'Record form',
  'native.ui.layout_component_table': 'Data table',
  'native.ui.layout_component_metric': 'Metric',
  'native.ui.layout_component_text': 'Text',
  'native.ui.layout_component_action': 'Action · {label}',
  'native.ui.layout_component_generic': 'Component',
  'native.ui.layout_action_width': 'Width',
  'native.ui.layout_action_width_full': 'Full',
  'native.ui.layout_action_width_compact': 'Compact',
  'native.ui.layout_action_alignment': 'Alignment',
  'native.ui.layout_action_align_start': 'Start',
  'native.ui.layout_action_align_center': 'Center',
  'native.ui.layout_action_align_end': 'End',
  'native.ui.layout_action_icon': 'Icon',
  'native.ui.layout_action_icon_default': 'Use action default',
  'native.ui.layout_row_container': 'Row container',
  'native.ui.layout_column_container': 'Column container',
  'native.ui.layout_table_columns': 'Table · {count} columns',
  'native.ui.layout_metric_type': '{type} metric',
  'native.ui.layout_records_from': 'Records from {label}',
  'native.ui.layout_page_root': 'Page layout',
  'native.ui.layout_sample_data_only': 'Sample data only · Preview',
  'native.ui.layout_sample_value_preview_only': 'Sample value · Preview only',
  'native.ui.layout_preview_reference': 'Example reference {value1}',
  'native.ui.layout_preview_reference_title': 'Example {value1} {value2}',
  'native.ui.layout_no_preview_columns':
      'Add fields and select columns to preview sample rows.',
  'native.ui.layout_action_unavailable': 'Action unavailable',
  'native.ui.doctypes': 'Record types',
  'native.ui.each_doctype_creates_a_records_page_these_settings_control_its_navigatio':
      'Each record type creates a records page. These settings control its navigation label, icon, and order; access still follows its permissions.',
  'native.ui.edit_extension_details': 'Edit application details',
  'native.ui.editable_draft_version': 'Editable draft · version {version}',
  'native.ui.edit_field': 'Edit field',
  'native.ui.edit_record': 'Edit record',
  'native.ui.edit_schema': 'Edit record type',
  'native.ui.enter_an_https_host_origin_or_http_for_a_same_device_loopback_host':
      'Enter an HTTPS Host origin, or HTTP for a same-device loopback Host.',
  'native.ui.existing_field_id': 'Existing field ID',
  'native.ui.existing_user_id': 'Existing user ID',
  'native.ui.export_declarative_package': 'Export declarative package',
  'native.ui.installed_local_version':
      'Active local version · {version}. Changes are not a release.',
  'native.ui.local_version_released': 'Released local version {version}.',
  'native.ui.no_released_versions': 'No released versions yet.',
  'native.ui.release_local_version_confirmation':
      'Ventio stores an immutable declarative snapshot on this device. This does not activate or install the application.',
  'native.ui.release_local_version_title': 'Release version {version}?',
  'native.ui.release_version': 'Release draft version',
  'native.ui.extensions_could_not_be_loaded':
      'Applications could not be loaded',
  'native.ui.fetch_the_latest_host_version_before_reviewing_this_conflict':
      'Fetch the latest Host version before reviewing this conflict.',
  'native.ui.field_id': 'Field ID',
  'native.ui.fields_define_what_the_generated_form_validates_and_stores':
      'Fields define what the generated form validates and stores.',
  'native.ui.filter_field': 'Filter field',
  'native.ui.generated_form_fields': 'Generated form fields',
  'native.ui.generated_list_view': 'Generated list view',
  'native.ui.generated_list_preview_summary':
      'The list shows {count} configured {columns} and will support search and local filters when activated.',
  'native.ui.bulk_edit_preview_records': 'Changes to {count} selected records',
  'native.ui.bulk_preview_more_records': 'and {count} more selected records',
  'native.ui.grid_fit_columns': 'Fit columns',
  'native.ui.grid_resize_column': 'Drag to resize column',
  'native.ui.grid_column_options': 'Column options',
  'native.ui.grid_column_move_left': 'Move left',
  'native.ui.grid_column_move_right': 'Move right',
  'native.ui.grid_column_widen': 'Widen',
  'native.ui.grid_column_narrow': 'Narrow',
  'native.ui.grid_open_record': 'Open record',
  'native.ui.grid_record_actions': 'Record actions',
  'native.ui.grid_page_number': 'Page {page}',
  'native.ui.grid_limit_notice':
      'Further records are not shown in this grid session.',
  'native.ui.layout_move_component_up': 'Move component up',
  'native.ui.layout_move_component_down': 'Move component down',
  'native.ui.layout_move_component_to_container': 'Move component to container',
  'native.ui.layout_remove_component': 'Remove component',
  'native.ui.preview_records_and_form': 'Preview records and form',
  'native.ui.grid_clear_filter': 'Clear filter',
  'native.ui.grid_clear_grouping': 'Clear grouping',
  'native.ui.grid_clear_search': 'Clear search',
  'native.ui.grid_clear_selection': 'Clear selection',
  'native.ui.grid_select_all_visible': 'Select all visible editable records on this page',
  'native.ui.grid_select_reference': 'Choose a related record',
  'native.ui.grid_loading_references': 'Loading related records…',
  'native.ui.grid_bulk_edit_field': 'Field to change',
  'native.ui.grid_choose_filter_field': 'Choose a filter field first',
  'native.ui.grid_filter_contains': 'Filter contains',
  'native.ui.grid_import_csv': 'Import CSV',
  'native.ui.grid_export_csv': 'Export CSV',
  'native.ui.grid_more_actions': 'More actions',
  'native.ui.grid_leave_dirty_body':
      'This record has changes that have not been saved. Save or discard them before leaving.',
  'native.ui.grid_leave_dirty_title': 'Unsaved changes',
  'native.ui.detail_drafts_leave_dirty_title': 'Unsaved comments or notes',
  'native.ui.detail_drafts_leave_dirty_body':
      'This comment or note has not been saved. Stay to keep it, or discard it before leaving.',
  'native.ui.grid_no_records': 'No records available yet.',
  'native.ui.grid_reference_filter_by_id':
      'Reference filters match record IDs.',
  'native.ui.grid_search_stored_values':
      'Search checks values stored in this workspace.',
  'native.ui.grid_remove_sort': 'Remove sort criterion',
  'native.ui.grid_selected_count': 'Selected: {count}',
  'native.ui.grid_reference_id_suffix': 'ID',
  'native.ui.grid_new_field_value': 'New value for {field}',
  'native.ui.grid_enter_valid_value': 'Enter a valid value.',
  'native.ui.bulk_edit_one_record': 'Changes to 1 selected record',
  'native.ui.bulk_edit_many_records': 'Changes to {count} selected records',
  'native.ui.bulk_edit_apply_count': 'Apply changes to {count} records',
  'native.ui.bulk_edit': 'Bulk edit',
  'native.ui.report_id_in_use': 'That report ID is already in use.',
  'native.ui.print_format_id_in_use': 'That print format ID is already in use.',
  'native.ui.section_id_in_use': 'That section ID is already in use.',
  'native.ui.field_id_in_use': 'That field ID is already in use.',
  'native.ui.doctype_id_in_use': 'That record type ID is already in use.',
  'native.ui.doctype_id_check_unavailable':
      'Could not verify record type IDs. Try again before saving.',
  'native.ui.module_id_in_use': 'That application ID is already in use.',
  'native.ui.enter_valid_application_id':
      'Use a valid application ID, such as com.example.inventory.',
  'native.ui.application_name_limit':
      'Enter an application name of 120 characters or fewer.',
  'native.ui.application_name_required': 'Enter an application name.',
  'native.ui.invalid_workflow_id':
      'Use a lowercase workflow ID of up to 64 letters, numbers, underscores, or hyphens.',
  'native.ui.create_workflow_version': 'Create workflow version',
  'native.ui.workflow_id': 'Workflow ID',
  'native.ui.workflow_name_for_id_suggestion':
      'Name for workflow ID suggestion',
  'native.ui.workflow_name_for_id_suggestion_help':
      'Used only to suggest the saved workflow ID; the workflow keeps its ID as its name. If no ID can be generated, the valid application-based ID remains.',
  'native.ui.workflow_version': 'Version',
  'native.ui.enter_valid_workflow_version':
      'Enter a whole workflow version greater than zero.',
  'native.ui.workflow_version_conflict':
      'That workflow ID and version already exist, or the version is older. Choose a different ID for a new workflow or a higher version for this workflow.',
  'native.ui.workflow_version_published': 'Workflow version published.',
  'native.ui.workflow_publish_failed':
      'The workflow version could not be published.',
  'native.ui.invalid_workflow_state_id':
      'Enter a unique state ID using lowercase letters, numbers, underscores, or hyphens.',
  'native.ui.workflow_state_label_required': 'Enter a state name.',
  'native.ui.new_workflow_state_id': 'New state ID',
  'native.ui.new_workflow_state_name': 'New state name',
  'native.ui.invalid_mapping_id':
      'Use a lowercase mapping ID of up to 64 letters, numbers, underscores, or hyphens.',
  'native.ui.invalid_graph_id':
      'Use a lowercase graph ID of up to 64 letters, numbers, underscores, or hyphens.',
  'native.ui.s072_graph_version_conflict':
      'That graph version is already active. Choose a higher version to activate it again.',
  'native.ui.invalid_print_layout_id':
      'Use a lowercase print layout ID of up to 64 letters, numbers, or underscores.',
  'native.ui.workspace_preferences_unsaved_body':
      'Workspace settings have unsaved changes. Save or discard your changes before leaving.',
  'native.ui.print_layout_id': 'Print layout ID',
  'native.ui.print_layout_label': 'Print layout name',
  'native.ui.create_print_layout': 'Create print layout',
  'native.ui.edit_print_layout': 'Edit print layout',
  'native.ui.enter_print_layout_label':
      'Enter a print layout name of up to 120 characters.',
  'native.ui.action_id_in_use': 'That action ID is already in use.',
  'native.ui.relationship_id_in_use': 'That relationship ID is already in use.',
  'native.ui.reference_title_field': 'Relationship display field',
  'native.ui.reference_title_field_auto':
      'Automatic (choose a readable text field)',
  'native.ui.reference_title_field_help':
      'Choose the field shown when another record links here. Only readable values are displayed.',
  'native.ui.action_configuration_invalid':
      'Enter a valid action ID, English label, placement, kind, and same-app target.',
  'native.ui.preview_application': 'Preview application',
  'native.ui.host_authorization_required': 'Host authorization required',
  'native.ui.host_authoritative_records': 'Host-authoritative records',
  'native.ui.host_denied_list_query_body':
      'The Host denied this record query. Cached records remain stored locally but are hidden until an authorized Host query succeeds.',
  'native.ui.host_records_list_verified_scope':
      'The Host-approved package and exact company/branch scope were verified. Accepted records are cached locally; new changes remain provisional until a Host receipt arrives.',
  'native.ui.host_record_refresh_failed_body':
      'The Host query did not complete. Retry to refresh records; cached records remain subject to Host authorization.',
  'native.ui.host_record_local_edits':
      'Host record · Local changes are provisional',
  'native.ui.host_record_revision_notice':
      'The Host accepted revision {revision}. Saving changes creates a pending command and requires a new Host receipt.',
  'native.ui.generated_page_settings': 'Generated page settings',
  'native.ui.host_approved_package': 'Host-approved package',
  'native.ui.host_denied_record_access': 'Host denied record access',
  'native.ui.host_origin': 'Host origin',
  'native.ui.host_records_were_not_refreshed':
      'Host records were not refreshed',
  'native.ui.host_validates_this_exact_branch_scope_on_every_change':
      'Host validates this exact branch scope on every change',
  'native.ui.install_extension_package': 'Import application',
  'native.ui.install_from_host': 'Install from Host',
  'native.ui.install_host_approved_extension':
      'Install Host-approved extension',
  'native.ui.install_on_this_device': 'Install on this device',
  'native.ui.install_package': 'Install package',
  'native.ui.installing_this_package_saves_a_local_draft_on_this_device_it_does_not_a':
      'Installing this package saves a local draft on this device. It does not approve or publish it through Host.',
  'native.ui.it_must_exist_in_the_new_schema':
      'It must exist in the new schema.',
  'native.ui.json_scalar_value': 'JSON scalar value',
  'native.ui.keep_field': 'Keep field',
  'native.ui.keep_local': 'Keep local',
  'native.ui.label': 'Label',
  'native.ui.last_updated': 'Last updated',
  'native.ui.list_page_columns': 'List page columns',
  'native.ui.load_more': 'Load more',
  'native.ui.load_more_host_records': 'Load more Host records',
  'native.ui.local_activation_controls_this_device_only_submit_this_declarative_packa':
      'Activation changes only this device. To share the application, submit it to Host for review first. Records remain provisional until Host confirms them.',
  'native.ui.local_command_queue': 'Local command queue',
  'native.ui.local_installation_only': 'Local installation only',
  'native.ui.local_package_validation_failed':
      'The declarative package could not be validated. Open Local diagnostics and review the correlation reference.',
  'native.ui.local_package_install_failed':
      'The declarative package could not be installed locally. Open Local diagnostics and review the correlation reference.',
  'native.ui.local_package_export_failed':
      'The declarative package could not be exported locally. Open Local diagnostics and review the correlation reference.',
  'native.ui.local_only': 'LOCAL ONLY',
  'native.ui.local_only_demonstration': 'Local-only demonstration',
  'native.ui.local_records_host_scope_unavailable':
      'The selected Host scope remains authoritative. The list below contains locally saved provisional records; connect or retry before treating them as shared data.',
  'native.ui.local_records_host_unavailable':
      'Local records · Host unavailable',
  'native.ui.local_records_need_host_connection':
      'Records stay on this device as provisional work until an authenticated Host connection is configured.',
  'native.ui.list_preview_activation_body':
      'Explore this records page in preview mode. Changes made here are not saved; activate the application, then open it to create and save records.',
  'native.ui.metadata_preview': 'Preview mode',
  'native.ui.lower_values_appear_first_values_from_0_to_10000_are_supported':
      'Lower values appear first. Values from 0 to 10000 are supported.',
  'native.ui.maintenance_requests': 'Maintenance Requests',
  'native.ui.manage_roles_access': 'Manage roles & access',
  'native.ui.maximum_length': 'Maximum length',
  'native.ui.maximum_value': 'Maximum value',
  'native.ui.maximum_value_summary': 'max {maximum}',
  'native.ui.maximum_length_summary': 'max length {maximum}',
  'native.ui.minimum_length': 'Minimum length',
  'native.ui.minimum_value': 'Minimum value',
  'native.ui.minimum_value_summary': 'min {minimum}',
  'native.ui.minimum_length_summary': 'min length {minimum}',
  'native.ui.module_id': 'Module ID',
  'native.ui.navigation_icon': 'Navigation icon',
  'native.ui.navigation_order': 'Navigation order',
  'native.ui.new_extension': 'New application',
  'native.ui.new_record': 'New record',
  'native.ui.new_field_id': 'New field ID',
  'native.ui.new_request': 'New request',
  'native.ui.no_approved_extensions_are_available_for_this_host_scope':
      'No approved extensions are available for this Host scope.',
  'native.ui.no_data_transformations_safe_optional_additions_and_widened_constraints':
      'No data transformations. Safe optional additions and widened constraints need no step.',
  'native.ui.no_doctypes_yet': 'No record types yet',
  'native.ui.no_filter': 'No filter',
  'native.ui.no_host_connection_is_configured_the_fixture_below_is_simulated_and_cann':
      'No Host connection is configured. The fixture below is simulated and cannot confirm shared state.',
  'native.ui.no_matching_records': 'No matching records',
  'native.ui.no_matching_icons': 'No matching icons.',
  'native.ui.target_record_type': 'Target record type',
  'native.ui.no_record_operations_are_enabled_for_this_doctype':
      'No record operations are enabled for this record type.',
  'native.ui.no_requests_yet': 'No requests yet',
  'native.ui.no_roles_are_defined_yet_create_a_role_add_namespaced_permissions_then_a':
      'No roles are defined yet. Create a role, add namespaced permissions, then assign it to an existing user in this branch.',
  'native.ui.no_users_are_assigned_in_this_branch':
      'No users are assigned in this branch.',
  'native.ui.not_set': 'Not set',
  'native.ui.offline_first_proof': 'Offline-first proof',
  'native.ui.offline_queue_proof': 'Offline queue proof',
  'native.ui.open_generated_form': 'Open generated form',
  'native.ui.open_records': 'Open records',
  'native.ui.optional': 'Optional',
  'native.ui.operation_not_declared': 'Operation not declared',
  'native.ui.package_json': 'Package JSON',
  'native.ui.page_title': 'Page title',
  'native.ui.paste_a_ventio_declarative_package_it_can_contain_schemas_and_ui_metadat':
      'Paste a Ventio declarative package. It can contain schemas and UI metadata only; scripts, SQL and executable capabilities are rejected.',
  'native.ui.paste_from_clipboard': 'Paste from clipboard',
  'native.ui.permission_key': 'Permission key',
  'native.ui.permissions': 'Permissions',
  'native.ui.permissions_and_operations': 'Permissions and operations',
  'native.ui.preview': 'Preview',
  'native.ui.preview_form': 'Preview form',
  'native.ui.preview_only': 'Preview only',
  'native.ui.provisional_device_record': 'Provisional device record',
  'native.ui.provisional_record_notice':
      'This record is stored locally. The Host has not accepted it yet; a Host receipt is required before it becomes shared data.',
  'native.ui.form_preview_cannot_save':
      'Values are for preview and cannot be saved.',
  'native.ui.form_operation_not_declared':
      'This record type does not declare the required create or update operation.',
  'native.ui.correct_form_errors_before_saving':
      'Correct the highlighted form errors before saving.',
  'native.ui.form_save_failed': 'The record could not be saved. Try again.',
  'native.ui.saved_record_needs_queue_recovery':
      'The record was saved locally, but its Host command needs recovery.',
  'native.ui.problem_description': 'Problem description',
  'native.ui.provisional_local_records': 'Provisional local records',
  'native.ui.read_operation_is_not_declared': 'Read operation is not declared',
  'native.ui.record_id_fallback': 'Record {recordId}',
  'native.ui.record_list_load_failed_body':
      'The records could not be loaded from this device. Try again.',
  'native.ui.record_revision': 'Revision {revision}',
  'native.ui.record_revision_host_confirmed':
      'Revision {revision} · confirmed by Host',
  'native.ui.record_revision_local_only': 'Revision {revision} · local only',
  'native.ui.read_permission_optional': 'Read permission (optional)',
  'native.ui.records_could_not_be_loaded': 'Records could not be loaded',
  'native.ui.refresh_approved_extensions': 'Refresh approved extensions',
  'native.ui.refresh_host_version': 'Refresh Host version',
  'native.ui.refresh_records': 'Refresh records',
  'native.ui.refresh_roles': 'Refresh roles',
  'native.ui.related_doctype': 'Related record type',
  'native.ui.relationship': 'Relationship',
  'native.ui.remote_hosts_require_https': 'Remote Hosts require HTTPS.',
  'native.ui.removal_is_allowed_only_when_the_extension_has_no_local_records_this_act':
      'Removal is allowed only when the extension has no local records. This action cannot publish or revoke a shared Host extension.',
  'native.ui.remove': 'Remove',
  'native.ui.remove_field': 'Remove field',
  'native.ui.remove_field_from_this_draft': 'Remove field from this draft?',
  'native.ui.remove_migration_step': 'Remove migration step',
  'native.ui.remove_this_local_extension': 'Remove this local application?',
  'native.ui.rename': 'Rename',
  'native.ui.replace_local_values': 'Replace local values',
  'native.ui.required_field': 'Required field',
  'native.ui.resolve_record_conflict': 'Resolve record conflict',
  'native.ui.retry': 'Retry',
  'native.ui.retry_host_query': 'Retry Host query',
  'native.ui.retry_queue_recovery': 'Retry queue recovery',
  'native.ui.review_and_resolve_conflict': 'Review and resolve conflict',
  'native.ui.review_extension_package': 'Review application package',
  'native.ui.review_record_conflict': 'Review record conflict',
  'native.ui.role_actions': 'Role actions',
  'native.ui.role_id': 'Role ID',
  'native.ui.roles_access': 'Roles & access',
  'native.ui.roles_group_permissions_for_this_tenant_host_checks_every_affected_branc':
      'Roles group permissions for this tenant. Host checks every affected branch before changing a shared role. The role management permission itself can only be granted directly by a trusted Host operator.',
  'native.ui.run_local_fixture': 'Run local fixture',
  'native.ui.save': 'Save',
  'native.ui.save_changes': 'Save changes',
  'native.ui.save_on_device': 'Save on device',
  'native.ui.save_field': 'Save field',
  'native.ui.save_record_type': 'Save record type',
  'native.ui.unsaved_record_type_changes': 'Unsaved record type changes',
  'native.ui.saved_requests_will_remain_in_this_device_s_local_queue_after_the_app_re':
      'Saved requests will remain in this device’s local queue after the app restarts.',
  'native.ui.schema_designer': 'Record type designer',
  'native.ui.search_icons': 'Search icons',
  'native.ui.search_records': 'Search records',
  'native.ui.selected_record_number': 'Selected record {number}',
  'native.ui.semantic_version_for_example_0_1_0':
      'Semantic version, for example 0.1.0.',
  'native.ui.separate_stable_values_with_commas':
      'Separate stable values with commas.',
  'native.ui.shown_in_extension_navigation_and_on_the_records_page':
      'Shown in application navigation and on the records page.',
  'native.ui.sort_by': 'Sort by',
  'native.ui.descending': 'Descending',
  'native.ui.create_report': 'Create report',
  'native.ui.enter_report_label': 'Enter a report label.',
  'native.ui.enter_valid_report_id':
      'Use lowercase letters, numbers and underscores; start with a letter.',
  'native.ui.group_by_field': 'Group by field',
  'native.ui.no_reports_yet': 'No reports yet',
  'native.ui.none': 'None',
  'native.ui.report_filter_field': 'Filter field',
  'native.ui.report_grand_total': 'Grand total',
  'native.ui.report_export_csv': 'Export CSV',
  'native.ui.report_export_pdf': 'Export PDF',
  'native.ui.report_id': 'Report ID',
  'native.ui.report_label': 'Report label',
  'native.ui.report_schedule_last_run': 'Last run: {time}',
  'native.ui.report_schedule_next': 'Next: {time} ({zone})',
  'native.ui.report_schedule_open_folder': 'Open folder',
  'native.ui.report_schedule_open_output': 'Open report',
  'native.ui.report_schedule_local_time_preview':
      'Scheduled for {time} ({zone})',
  'native.ui.report_schedule_output_missing':
      'This report output is no longer available.',
  'native.ui.report_schedule_output_open_failed':
      'The report could not be opened.',
  'native.ui.report_schedule_pdf_bar_chart': 'Bar chart · {chart}',
  'native.ui.report_schedule_pdf_content': 'PDF content',
  'native.ui.report_schedule_pdf_data_only': 'Data only',
  'native.ui.report_schedule_pdf_chart': '{type} chart · {chart}',
  'native.ui.report_schedule_time_adjusted':
      'Adjusted to {time} ({zone}) for the time-zone transition.',
  'native.ui.report_schedule_time_zone_invalid': 'Choose a valid time zone.',
  'native.ui.report_schedule_title': 'Schedule report',
  'native.ui.report_schedule_current_access':
      'Runs using the current report and workspace access.',
  'native.ui.report_schedule_current_filters': 'Current report filters',
  'native.ui.report_schedule_filter_any': 'Any',
  'native.ui.report_schedule_invalid_date_time':
      'Choose a valid first date and time.',
  'native.ui.report_schedule_retention_bounds':
      'Retention must be between 0 and {maximum} days.',
  'native.ui.report_schedule_daily_occurrence_bounds':
      'Daily runs must be bounded to 1–{maximum} occurrences.',
  'native.ui.report_schedule_sign_in_required':
      'Sign in to the local workspace to create a schedule.',
  'native.ui.report_schedule_saved': 'Report schedule saved.',
  'native.ui.report_schedule_save_failed':
      'The report schedule could not be saved. Check access, time zone, and report details.',
  'native.ui.report_schedule_change_failed':
      'The schedule could not be changed under the current policy.',
  'native.ui.report_schedule_output_format': 'Output format',
  'native.ui.report_schedule_first_local_time': 'First local date and time',
  'native.ui.report_schedule_choose_date_time': 'Choose date and time',
  'native.ui.report_schedule_time_zone': 'Time zone',
  'native.ui.report_schedule_repeat_daily': 'Repeat daily',
  'native.ui.report_schedule_daily_bounded':
      'Daily schedules stop after a fixed number of runs.',
  'native.ui.report_schedule_maximum_daily_occurrences':
      'Maximum daily occurrences',
  'native.ui.report_schedule_daily_occurrences_range':
      'Between 1 and {maximum}',
  'native.ui.report_schedule_skip_missed_runs': 'Skip missed runs',
  'native.ui.report_schedule_run_once_after_missed':
      'Run once after a missed time',
  'native.ui.report_schedule_missed_run_policy': 'Missed-run policy',
  'native.ui.report_schedule_output_retention_days': 'Output retention in days',
  'native.ui.report_schedule_output_retention_helper':
      'Saved under the approved Ventio reports folder; 0–{maximum} days.',
  'native.ui.report_schedule_time_zone_search': 'Search city or region',
  'native.ui.report_schedule_save': 'Save report schedule',
  'native.ui.report_schedule_your_schedules': 'Your report schedules',
  'native.ui.report_schedule_recent_executions': 'Recent report executions',
  'native.ui.report_schedule_history_scan_limit':
      'Showing up to 100 matching executions. This view scans at most 10,000 recent execution records; older matches may not appear here.',
  'native.ui.report_schedule_list_scan_limit':
      'Showing up to 100 matching schedules. This view scans at most 10,000 owned schedules; some matches may be outside this view.',
  'native.ui.report_schedule_unavailable':
      'Schedules are unavailable under the current policy.',
  'native.ui.report_schedule_no_schedules': 'No report schedules yet.',
  'native.ui.report_schedule_pause': 'Pause schedule',
  'native.ui.report_schedule_resume': 'Resume schedule',
  'native.ui.report_schedule_cancel': 'Cancel schedule',
  'native.ui.report_schedule_execution_pending': 'Pending',
  'native.ui.report_schedule_execution_running': 'Running',
  'native.ui.report_schedule_execution_retry': 'Retry scheduled',
  'native.ui.report_schedule_execution_completed': 'Completed',
  'native.ui.report_schedule_execution_failed': 'Failed',
  'native.ui.report_schedule_attention':
      'Needs attention. Check access and output availability.',
  'native.ui.report_schedule_dst_repeated_earlier':
      'When clocks repeat, the earlier occurrence is used.',
  'native.ui.report_schedule_device_zone_fallback':
      'UTC is selected when the device zone cannot be matched safely.',
  'native.ui.report_schedule_runs': 'Runs scheduled: {enqueued}/{maximum}',
  'native.ui.report_schedule_state_active': 'Active',
  'native.ui.report_schedule_state_cancelled': 'Cancelled',
  'native.ui.report_schedule_state_completed': 'Completed',
  'native.ui.report_schedule_state_paused': 'Paused',
  'native.ui.report_schedule_missed_catch_up': 'Missed-run catch-up is enabled',
  'native.ui.report_schedule_chart_unavailable':
      'Choose a configured chart or data-only output.',
  'native.ui.report_schedule_execution_status_unavailable':
      'Execution status is unavailable under the current sign-in or access policy.',
  'native.ui.report_schedule_no_executions': 'No report executions yet.',
  'native.ui.report_schedule_updated': 'Updated {time}',
  'native.ui.report_schedule_attempt_count': 'attempt {count}',
  'native.ui.report_schedule_retry_at': 'Retry at {time}',
  'native.ui.report_schedule_once': 'Once',
  'native.ui.report_schedule_every_days': 'Every {count} days',
  'native.ui.report_schedule_first_run': 'First run: {time} ({zone})',
  'native.ui.report_schedule_first_run_at': 'First run: {time} ({zone})',
  'native.ui.report_schedule_missed_skip': 'Skip missed runs',
  'native.ui.report_schedule_missed_run_once': 'Run once after a missed time',
  'native.ui.report_summary': 'Summary',
  'native.ui.report_schedule_action': 'Schedule report',
  'native.ui.report_pdf_content_choice': 'Choose PDF content',
  'native.ui.report_pdf_data_only': 'Data only',
  'native.ui.report_chart_bar': 'Bar',
  'native.ui.report_chart_line': 'Line',
  'native.ui.report_chart_pie': 'Pie',
  'native.ui.report_value_unavailable': 'Unavailable',
  'native.ui.record_save_calculation_unavailable':
      'The calculated values could not be checked. Review the input values and try again.',
  'native.ui.record_save_validation_failed':
      'A required or valid value is missing. Review the fields and calculated inputs before saving.',
  'native.ui.record_save_revision_conflict':
      'This record changed while you were editing it. Reload the latest version before trying again.',
  'native.ui.record_save_duplicate':
      'This record could not be saved because its identifier or a value that must be unique is already in use. Check the records list and change any duplicate values before retrying.',
  'native.ui.reports': 'Reports',
  'native.ui.report_detail_fields_unavailable':
      'The selected report fields may no longer be available or supported. Review the report fields or access and try again.',
  'native.ui.reports_are_saved_as_bounded_package_metadata_and_host_permissions_are_rechecked':
      'Reports are saved as bounded package metadata. Host permissions are checked again for each query.',
  'native.ui.save_report': 'Save report',
  'native.ui.s072_condition_action_graph': 'Conditions and actions',
  'native.ui.s071_run_rules': 'Run rules manually',
  'native.ui.s071_rules_unavailable':
      'Business rules are unavailable for the active local application.',
  'native.ui.s072_draft_only_notice':
      'This graph stays a local draft until you activate it. You can run it manually or configure approved after-commit event bindings.',
  'native.ui.s072_save_local_draft': 'Save local draft',
  'native.ui.s072_delete_local_draft': 'Delete local draft',
  'native.ui.s072_draft_saved': 'Condition/action draft saved on this device.',
  'native.ui.s072_activate_graph': 'Activate graph',
  'native.ui.s072_activation_success': 'Graph activated.',
  'native.ui.s072_activation_failure': 'Graph activation failed.',
  'native.ui.s072_run_graph': 'Run graph',
  'native.ui.s072_run_success': 'Graph run completed.',
  'native.ui.s072_run_failure': 'Graph run failed.',
  'native.ui.s072_event_bindings': 'Approved event bindings',
  'native.ui.s072_event_kind': 'Event',
  'native.ui.s072_event_phase': 'Phase',
  'native.ui.s072_graph_revision': 'Approved graph revision',
  'native.ui.s072_event_binding_add': 'Add event binding',
  'native.ui.s072_event_binding_remove': 'Remove event binding',
  'native.ui.s072_graph_id': 'Graph ID',
  'native.ui.s072_graph_version': 'Graph version',
  'native.ui.s072_after_commit': 'After commit',
  'native.ui.s072_record_revision': '{value1} · revision {value2}',
  'native.ui.s072_run_receipt_summary':
      'Receipt {value1} · {value2} completed · {value3} failed',
  'native.ui.s072_add_condition': 'Add condition branch',
  'native.ui.s072_add_action': 'Add action step',
  'native.ui.s072_match_conditions': 'Match conditions',
  'native.ui.s072_match_all': 'All conditions',
  'native.ui.s072_match_any': 'Any condition',
  'native.ui.s072_unconditional_branch':
      'No clauses yet; this branch condition is true.',
  'native.ui.s072_add_condition_clause': 'Add condition clause',
  'native.ui.s072_add_nested_condition': 'Add nested condition',
  'native.ui.s072_nested_group': 'Nested condition group',
  'native.ui.s072_nest_condition': 'Nest with another condition',
  'native.ui.s072_existing_condition': 'Existing condition expression',
  'native.ui.s074_open_mapping': 'Data mappings',
  'native.ui.s074_data_mapping_editor': 'Data mapping draft',
  'native.ui.s074_mapping_draft_only': 'Local draft only',
  'native.ui.s074_mapping_draft_only_body':
      'This mapping is saved only as a user draft. It does not activate, execute, or change the installed package.',
  'native.ui.s074_mapping_id': 'Mapping ID',
  'native.ui.s074_reference_field': 'Reference field',
  'native.ui.s074_source_field': 'Readable source field',
  'native.ui.s074_target_field': 'Writable target field',
  'native.ui.s074_semantics': 'Value behavior',
  'native.ui.s074_snapshot': 'Snapshot on reference selection',
  'native.ui.s074_live': 'Live value',
  'native.ui.s074_refresh_policy': 'Live refresh policy',
  'native.ui.s074_manual_refresh': 'Manual refresh',
  'native.ui.s074_on_source_change': 'On source change',
  'native.ui.s074_activate_mapping': 'Activate mapping',
  'native.ui.s074_deactivate_mapping': 'Deactivate mapping',
  'native.ui.s074_mapping_active': 'Mapping active for this scope.',
  'native.ui.s074_mapping_inactive': 'Mapping is not active.',
  'native.ui.s074_mapping_activated': 'Mapping activated for this scope.',
  'native.ui.s074_mapping_deactivated': 'Mapping deactivated for this scope.',
  'native.ui.s074_apply_mapping': 'Apply data mapping',
  'native.ui.s074_refresh_mapping': 'Refresh mapped fields',
  'native.ui.s075_process_pending': 'Process pending automations',
  'native.ui.s075_no_pending': 'No pending automations were available.',
  'native.ui.s075_recovery_summary':
      '{value1} completed · {value2} disabled · {value3} retries scheduled · {value4} failed',
  'native.ui.s075_recovery_unavailable':
      'Pending automations could not be processed. Sign in again or review local access.',
  'native.ui.s074_mapping_applied': 'Data mapping applied.',
  'native.ui.s074_mapping_unavailable':
      'No active data mapping is available for this record.',
  'native.ui.s074_live_mapping_authoring_notice':
      'Source-change delivery is an authoring policy; automatic refresh remains pending.',
  'native.ui.s074_add_copy_rule': 'Add field copy',
  'native.ui.s074_copy_rules': 'Field copy rules',
  'native.ui.s074_no_copy_rules': 'No fields are mapped yet.',
  'native.ui.s074_save_draft': 'Save mapping draft',
  'native.ui.s074_delete_draft': 'Delete mapping draft',
  'native.ui.s074_mapping_draft_saved':
      'Data mapping draft saved on this device.',
  'native.ui.s074_mapping_draft_deleted': 'Data mapping draft deleted.',
  'native.ui.s074_mapping_catalog_unavailable':
      'The active schema or current field permissions are unavailable.',
  'native.ui.s074_mapping_catalog_changed':
      'The current schema or field permissions changed. Refresh the authoring catalog before saving.',
  'native.ui.s074_mapping_rule_limit_or_duplicate':
      'Each target field can be mapped once, up to the supported rule limit.',
  'native.ui.s074_no_authorized_reference_fields':
      'No current writable reference field with readable source fields is available.',
  'native.ui.s072_field': 'Field',
  'native.ui.s072_operator': 'Operator',
  'native.ui.s072_value': 'Value',
  'native.ui.s072_negate_condition': 'Negate condition',
  'native.ui.s072_action': 'Action',
  'native.ui.s072_set_field': 'Set field',
  'native.ui.s072_create_record': 'Create record',
  'native.ui.s072_update_record': 'Update record',
  'native.ui.s072_show_message': 'Show message',
  'native.ui.s072_message_key': 'Stable message key',
  'native.ui.s072_action_target': 'Action target',
  'native.ui.s072_assignment_field': 'Field to set',
  'native.ui.s072_record_id': 'Record ID reference',
  'native.ui.s072_no_action_targets': 'No writable action target is available.',
  'native.ui.s072_no_set_field_target':
      'No writable update field is available.',
  'native.ui.s072_requires_scalar_fields':
      'Add at least one supported scalar field before authoring conditions or actions.',
  'native.ui.s072_value_type': 'Value ({value1})',
  'native.ui.s072_route_when_true': 'When true, continue to',
  'native.ui.s072_route_when_false': 'When false, continue to',
  'native.ui.s072_route_when_null': 'When null, continue to',
  'native.ui.s072_route_next': 'Then continue to',
  'native.ui.source_doctype': 'Source record type',
  'native.ui.sum_numeric_field': 'Sum numeric field',
  'native.ui.stable_identifier_use_letters_numbers_and_underscores':
      'Stable identifier. Start with an uppercase letter, then use letters, numbers and underscores.',
  'native.ui.stable_namespaced_id_it_cannot_be_changed_later':
      'This application ID becomes permanent after you create the application.',
  'native.ui.start_with_an_extension': 'Start with an application',
  'native.ui.submit_candidate': 'Submit candidate',
  'native.ui.submit_extension_for_host_review':
      'Submit extension for Host review?',
  'native.ui.submit_package_for_host_review': 'Submit package for Host review',
  'native.ui.supported_operations_preserve_data_rename_a_field_or_populate_a_constant':
      'Supported operations preserve data: rename a field, or populate a constant scalar where a field is missing or null. Type conversion and field deletion are not supported.',
  'native.ui.sync_pending': 'Sync pending',
  'native.ui.sync_pending_commands_with_host':
      'Sync pending commands with Host',
  'native.ui.sync_pending_records': 'Sync pending records',
  'native.ui.target_field': 'Target field',
  'native.ui.text': 'Text',
  'native.ui.field_type_text': 'Text',
  'native.ui.field_type_long_text': 'Long text',
  'native.ui.field_type_integer': 'Whole number',
  'native.ui.field_type_decimal': 'Decimal',
  'native.ui.field_type_date': 'Date',
  'native.ui.field_type_datetime': 'Date and time',
  'native.ui.field_type_boolean': 'Yes or no',
  'native.ui.field_type_enum': 'Choice',
  'native.ui.field_type_reference': 'Record reference',
  'native.ui.field_type_table': 'Table data',
  'native.ui.the_extension_declares_read_create_and_update_permission_keys_it_cannot':
      'The extension declares read, create and update permission keys. It cannot grant them to users or add trusted Host capabilities. A Host administrator must approve and grant each exact scope.',
  'native.ui.the_host_approved_this_metadata_package_installing_saves_it_on_this_devi':
      'The Host approved this metadata package. Installing saves it on this device as a draft; activate it after reviewing its fields and dependencies.',
  'native.ui.the_old_value_is_retained_under_the_new_id':
      'The old value is retained under the new ID.',
  'native.ui.this_doctype_does_not_grant_the_update_operation_so_merged_values_cannot':
      'This DocType does not grant the update operation, so merged values cannot be submitted.',
  'native.ui.this_doctype_does_not_permit_listing_or_opening_records_on_this_device':
      'This record type does not permit listing or opening records on this device.',
  'native.ui.this_extension_was_removed': 'This application was removed.',
  'native.ui.this_removes_the_saved_host_scope_and_this_endpoint_s_device_credential':
      'This removes the saved Host scope and this endpoint’s device credential. Local drafts and records stay on this device.',
  'native.ui.this_replaces_the_local_provisional_values_with_the_latest_host_values_o':
      'This replaces the local provisional values with the latest Host values on this device. The Host record is not changed.',
  'native.ui.try_again': 'Try again',
  'native.ui.updated': 'Updated',
  'native.ui.use_host': 'Use Host',
  'native.ui.use_host_version': 'Use Host version?',
  'native.ui.use_this_scope': 'Use this scope',
  'native.ui.users_in_this_branch': 'Users in this branch',
  'native.ui.validate_package': 'Validate package',
  'native.ui.ventio_extension_builder': 'Ventio · Application Builder',
  'native.ui.ventio_framework': 'Ventio Framework',
  'native.ui.verify_host': 'Verify Host',
  'native.ui.version': 'Version',
  'native.ui.version_history': 'Version history',
  'native.ui.value_at_least': 'Enter a value of at least {minimum}.',
  'native.ui.value_at_most': 'Enter a value no greater than {maximum}.',
  'native.ui.use_lowercase_namespaced_permission_key':
      'Use a lower-case namespaced permission key.',
  'native.ui.role_management_requires_trusted_operator':
      'Role management must be granted directly by a trusted operator.',
  'native.ui.whole_number': 'Whole number',
  'native.ui.workspace_actions': 'Workspace actions',
  'native.ui.write_permission_optional': 'Write permission (optional)',
  'native.ui.yes_no': 'Yes / no',
  'native.ui.your_extensions': 'Your applications',
  'native.ui.enable_document_numbering': 'Enable document numbering',
  'native.ui.enable_governed_document_lifecycle':
      'Enable governed document lifecycle',
  'native.ui.governed_document_lifecycle_help':
      'The Host applies Submit, Cancel and Amend atomically. If numbering is enabled, it assigns the official number during Submit.',
  'native.ui.submit_document': 'Submit document',
  'native.ui.cancel_document': 'Cancel document',
  'native.ui.amend_document': 'Amend document',
  'native.ui.amendment_field_conflict':
      'The amended-from field must be an optional read-only reference to this DocType.',
  'native.ui.business_operation_inputs_unavailable':
      'This operation requires inputs that are not supported by this form yet.',
  'native.ui.business_operation_queue_failed':
      'The operation could not be saved to the durable Host queue.',
  'native.ui.document_numbers_are_provisional_offline_and_assigned_by_the_host_on_submit':
      'Numbers are assigned automatically in SQLite and remain unchanged after the record is created.',
  'native.ui.numbering_series_id': 'Numbering series ID',
  'native.ui.stable_series_id_lowercase_letters_numbers_hyphens_or_underscores':
      'Use a stable ID with lowercase letters, numbers, hyphens or underscores.',
  'native.ui.enter_a_valid_numbering_series_id':
      'Enter a valid numbering series ID.',
  'native.ui.official_number_field': 'Official number field',
  'native.ui.choose_an_optional_read_only_text_field_with_room_for_a_provisional_name':
      'Choose an optional, read-only text field to store the immutable display number.',
  'native.ui.choose_a_valid_number_field':
      'Choose a valid read-only text field for the number.',
  'native.ui.number_prefix': 'Number prefix',
  'native.ui.enter_a_literal_number_prefix':
      'Use a literal prefix with uppercase letters, numbers, dots, slashes or hyphens.',
  'native.ui.number_zero_padding': 'Number zero-padding width',
  'native.ui.choose_a_width_between_1_and_12': 'Choose a width from 1 to 12.',
  'native.ui.host_setup_menu': 'Host setup',
  'native.ui.host_setup_title': 'Host setup',
  'native.ui.host_setup_admin_required': 'Request Windows setup approval',
  'native.ui.host_setup_admin_explanation':
      'Completing Host setup requires Windows Administrator approval. Continue to authorize only the protected setup component; Ventio itself stays at normal user privileges.',
  'native.ui.host_setup_continue_as_admin':
      'Continue with Administrator access',
  'native.ui.host_setup_windows_only':
      'Host setup is available on a Windows Host installation.',
  'native.ui.host_setup_postgres': 'PostgreSQL service',
  'native.ui.host_setup_service': 'Ventio Host service',
  'native.ui.host_setup_not_installed': 'Not installed',
  'native.ui.host_setup_stopped': 'Stopped',
  'native.ui.host_setup_start_pending': 'Starting',
  'native.ui.host_setup_stop_pending': 'Stopping',
  'native.ui.host_setup_running': 'Running',
  'native.ui.host_setup_unknown': 'Status unavailable',
  'native.ui.host_setup_progress_title': 'Setup progress',
  'native.ui.host_setup_scope_title': 'Initial Host scope',
  'native.ui.host_setup_scope_explanation':
      'Enter the tenant, company and branch identifiers for this Host. The Host grants the first administrator access only to this exact scope.',
  'native.ui.host_setup_tenant_id': 'Tenant ID',
  'native.ui.host_setup_company_id': 'Company ID',
  'native.ui.host_setup_branch_id': 'Branch ID',
  'native.ui.host_setup_first_admin': 'Create the first Host administrator',
  'native.ui.host_setup_store_credential':
      'Store the administrator credential securely',
  'native.ui.host_setup_readiness': 'Verify Host readiness',
  'native.ui.host_setup_credential_privacy':
      'Ventio runs as your normal Windows user. Windows requests Administrator approval only for the protected Host provisioning component. The first administrator credential is stored in Windows secure storage and is never shown.',
  'native.ui.host_setup_diagnostic_reference':
      'Diagnostic reference: {referenceId}',
  'native.ui.host_setup_diagnostic_not_saved':
      'This report could not be saved on this device, but you can still copy the safe summary.',
  'native.ui.host_setup_copy_diagnostics': 'Copy sanitized setup report',
  'native.ui.host_setup_diagnostic_copy_success':
      'Sanitized Host setup report copied.',
  'native.ui.host_setup_diagnostic_copy_failed':
      'The sanitized Host setup report could not be copied.',
  'native.ui.host_setup_start': 'Set up Host',
  'native.ui.host_setup_postgres_port_in_use':
      'Another process is using the local PostgreSQL port (54329). Free the port, then retry Host setup.',
  'native.ui.host_setup_retry': 'Retry Host setup',
  'native.ui.host_setup_check_readiness': 'Check Host readiness',
  'native.ui.host_progress_approval': 'Windows approval',
  'native.ui.host_progress_database': 'Database setup',
  'native.ui.host_progress_services': 'Host services',
  'native.ui.host_progress_verification': 'Final verification',
  'native.ui.host_progress_ready': 'Your Host is ready',
  'native.ui.host_progress_setting_up': 'Setting up your Host',
  'native.ui.host_progress_start_ready': 'Ready to set up your Host',
  'native.ui.host_progress_paused': 'Setup stopped',
  'native.ui.host_progress_instruction': 'Select Set up Host to continue.',
  'native.ui.host_progress_finished': 'Setup completed successfully.',
  'native.ui.host_progress_completed': 'Completed',
  'native.ui.host_progress_running': 'In progress',
  'native.ui.host_progress_pending': 'Pending',
  'native.ui.host_progress_failed': 'Failed',
  'native.ui.host_setup_open_workspace': 'Sign In',
  'native.ui.host_setup_complete':
      'Host is ready. The initial administrator credential and exact Host scope are stored securely on this device.',
  'native.ui.host_setup_status_unavailable':
      'Windows could not confirm the required service status. Check the Host installation and try again.',
  'native.ui.host_setup_first_admin_request_invalid':
      'The protected Host setup request could not be validated. Existing setup data was preserved.',
  'native.ui.host_setup_first_admin_database_failed':
      'The Host service could not connect to its PostgreSQL database while creating the first administrator. Existing setup data was preserved; review protected diagnostics before retrying.',
  'native.ui.host_setup_first_admin_recovery_failed':
      'The protected Recovery Authority could not complete first-administrator setup. Existing setup data was preserved; do not reset or remove the Host data.',
  'native.ui.host_setup_first_admin_identity_failed':
      'The Host could not commit the first administrator to its identity database. Existing setup data was preserved; review protected diagnostics before retrying.',
  'native.ui.host_setup_first_admin_helper_timeout':
      'The first-administrator helper exceeded its time limit. Existing setup data was preserved; review protected diagnostics before retrying.',
  'native.ui.host_setup_first_admin_result_invalid':
      'The first-administrator setup returned an invalid result. No credential was accepted, and existing setup data was preserved.',
  'native.ui.host_setup_first_admin_helper_failed':
      'The trusted first-administrator helper failed without a safe diagnostic code. Existing setup data was preserved.',
  'native.ui.host_setup_elevation_failed':
      'Windows did not start the protected Host setup component. Confirm the machine-wide Ventio installation and try again.',
  'native.ui.host_setup_broker_start_timeout':
      'Windows accepted the Host setup request, but Ventio did not receive a protected progress record. Keep the setup data intact and review diagnostics before retrying.',
  'native.ui.host_setup_scope_invalid':
      'Enter a tenant, company and branch ID using letters, numbers, periods, underscores, colons or hyphens. Each value must be 256 characters or fewer.',
  'native.ui.host_setup_failed_generic':
      'Host setup did not complete. Review the service status and retry. No credential was displayed.',
  'native.ui.host_setup_install_role_missing':
      'Host services are not installed. Run the unified Ventio installer and select the Host installation role.',
  'native.ui.host_setup_service_control_denied':
      'Windows denied access to the Host services. Continue with Administrator access and retry.',
  'native.ui.host_setup_service_start_failed':
      'A Ventio Host service stopped before it became ready. Review Host diagnostics and retry.',
  'native.ui.host_setup_service_timeout':
      'A Ventio Host service did not start before the timeout. Review Host diagnostics and retry.',
  'native.ui.host_setup_lan_network_required':
      'Host LAN HTTPS requires a Private or authenticated Domain network. Public networks stay closed. Connect this PC to a trusted network and retry.',
  'native.ui.host_setup_lan_firewall_failed':
      'Windows Firewall or organization policy did not accept the scoped Host HTTPS rule. Do not disable the firewall or allow the Public profile; ask an administrator to review the active network policy.',
  'native.ui.host_setup_existing_profile':
      'A different Host scope is already configured on this device. Disconnect that Host before setting up this one.',
  'native.ui.host_setup_credential_save_failed':
      'The administrator credential could not be saved securely. The protected setup result was preserved so setup can resume safely.',
  'native.ui.host_setup_response_invalid':
      'The local setup broker returned an invalid response. The credential was not accepted.',
  'native.ui.host_setup_credential_unavailable':
      'The protected first administrator result is unavailable to this Windows account. Keep the setup data intact and contact the Host administrator.',
  'native.ui.host_setup_broker_unavailable':
      'The protected local setup component is unavailable. Confirm that Ventio is installed machine-wide, then try again.',
  'native.ui.host_setup_acknowledgement_failed':
      'Ventio could not confirm that the protected setup result was saved. The setup data was preserved.',
  'native.ui.host_setup_readiness_timeout':
      'The Host services started, but the Host API did not become ready in time. The saved credential is retained for a safe retry.',
  'native.ui.host_setup_elevation_cancelled':
      'Host setup needs Administrator approval to register and start Windows services. No Host data was changed.',
  'native.ui.host_setup_application_elevated':
      'Ventio is running as Administrator. Close it and launch Ventio normally before starting Host setup.',
  'native.ui.host_setup_operation_timeout':
      'Host setup is still running or its progress record is unavailable. Keep this window open and check again before retrying.',
  'native.ui.host_setup_pending_mismatch':
      'A pending Host setup belongs to another Windows account or scope. Its data was preserved and was not resumed.',
  'native.ui.host_setup_existing_installation':
      'Ventio Host services or data already exist on this computer. Setup stopped to protect them; use the reviewed recovery workflow.',
  'native.ui.host_setup_migration_ledger_invalid':
      'The Host database migration ledger does not match the bundled migrations. Keep the Host data intact and review the diagnostic report before retrying.',
  'native.ui.host_setup_service_identity_conflict':
      'A Windows service using a Ventio service name does not match this installation. Setup stopped without changing it. Have an administrator review the existing service before continuing.',
  'native.ui.host_setup_already_running':
      'Another Host setup operation is still active. Leave its data unchanged and check its progress again before retrying.',
  'native.ui.host_setup_interrupted_requires_recovery':
      'The previous Host setup stopped or its progress record is stale. Ventio will not restart provisioning automatically because partial database changes may exist. Preserve the Host data and use the reviewed recovery process.',
  'native.ui.host_setup_payload_verification_failed':
      'Ventio could not verify the protected Host setup files. Setup did not continue. Repair the machine-wide Ventio installation before trying again.',
  'native.ui.host_setup_state_unavailable':
      'Ventio could not read or save the local setup checkpoint. No existing Host data was changed.',
  'native.ui.host_setup_identity_unavailable':
      'Ventio could not verify the current Windows account needed to protect the setup result.',
  'native.ui.host_setup_requester_identity_mismatch':
      'Windows started setup under a different account from the one that requested it. Setup stopped without returning credentials.',
  'native.ui.check_credential_update_title': 'Host credential update',
  'native.ui.check_credential_update_details':
      'Check for a Host-approved permission update. Ventio keeps this device identity, Host profile, SQLite records, and pending commands.',
  'native.ui.check_credential_update': 'Check for update',
  'native.ui.reissue_credential_title': 'Update this Client credential ceiling',
  'native.ui.reissue_credential_confirmation':
      'This keeps the current permissions and adds extension.package.read for this existing device. Confirm the exact identity and complete resulting permission ceiling, then approve the trusted Windows operation. Device: {deviceId}. Tenant: {tenantId}. User: {actorId}. Company: {companyId}. Branch: {branchId}. Resulting permissions: {permissions}.',
  'native.ui.authorize_credential_update': 'Review and continue',
  'native.ui.reissue_credential': 'Update permission ceiling',
  'native.ui.reconcile_credential_update': 'Reconcile update',
  'native.ui.credential_reissue_operator_state':
      'Trusted credential update: {state}',
  'native.ui.credential_reissue_device': 'Device: {deviceId}',
  'native.ui.credential_reissue_scope':
      'Tenant: {tenantId} · User: {actorId} · Company: {companyId} · Branch: {branchId}',
  'native.ui.credential_reissue_permissions':
      'Complete permission ceiling: {permissions}',
  'native.ui.credential_reissue_expires': 'Transition expires: {timestamp}',
  'native.ui.credential_reissue_reference':
      'Operation reference: {operationId}',
  'native.ui.credential_reissue_uac_cancelled':
      'Windows Administrator approval was cancelled. No new credential was issued. The operation reference is retained for safe reconciliation.',
  'native.ui.credential_reissue_none':
      'There is no pending Host credential update for this Client.',
  'native.ui.credential_reissue_applied':
      'The replacement credential was acknowledged and saved securely. This Client identity and its local data remain unchanged.',
  'native.ui.credential_reissue_staged':
      'The replacement credential is safely staged. Retry the update check to finish Host acknowledgment.',
  'native.ui.credential_reissue_expired':
      'The pending credential update expired before completion. The existing credential remains active; an operator can authorize a new request.',
  'native.ui.credential_reissue_rejected':
      'The Host rejected the pending update because its device, user, or current permission grants changed. Review the current scope and grants before requesting again.',
  'native.ui.credential_reissue_permission_denied':
      'The Host did not find the required current operator authority or target-user permission grant. Grant the business permission at this exact company and branch, then retry.',
  'native.ui.credential_reissue_reconcile_first':
      'A previous credential update for this device still needs reconciliation. Resume that exact operation before starting another update.',
  'native.ui.credential_reissue_unknown':
      'The Host may have prepared this credential update, but Ventio could not confirm the result. Keep the device and local data intact, then retry with the same operation reference.',
  'native.ui.credential_reissue_failed':
      'The trusted credential update did not complete. Keep the existing device and local data intact and review the safe operation reference.',
  'native.ui.render_failure_title': 'Ventio could not display this screen.',
  'native.ui.render_failure_details':
      'Open Local diagnostics from the workspace and copy the sanitized export.',
  'native.ui.return_to_workspace': 'Return to workspace',
  'native.ui.review_extension_candidates': 'Review extension candidates',
  'native.ui.host_error_code': 'Host error code: {code}',
  'native.ui.host_setup_intro_title':
      'Set up this installation as a Ventio Host',
  'native.ui.host_setup_intro_details':
      'This guided setup provisions PostgreSQL, applies Host migrations, registers the Windows services, creates the first Host administrator through the trusted local service, stores its credential securely, and verifies readiness. Windows requests Administrator approval only for the protected setup component.',
  'native.ui.approve_extension_candidate_title': 'Approve extension candidate?',
  'native.ui.approve_extension_candidate_confirmation':
      '{moduleId} {version} will become an approved Host release for this scope.',
  'native.ui.extension_candidate_result': 'Candidate {result}.',
  'native.ui.reject_extension_candidate_title': 'Reject extension candidate',
  'native.ui.approve': 'Approve',
  'native.ui.reject': 'Reject',
  'native.ui.reason': 'Reason',
  'native.ui.extension_rejection_reason_help':
      'The reason is stored in the Host audit record.',
  'native.ui.extension_candidate_review': 'Extension candidate review',
  'native.ui.refresh_candidates': 'Refresh candidates',
  'native.ui.extension_review_explanation':
      'Review declarative extension metadata and its digest before deciding. Ventio does not execute arbitrary package code. Decisions are recorded by the Host and become available to Clients only after approval.',
  'native.ui.extension_review_failed':
      'Review could not be completed. Reference: {reference}',
  'native.ui.no_pending_candidates': 'No pending candidates.',
  'native.ui.submitted_by': 'Submitted by {actorId}',
  'native.ui.submitted_at': 'Submitted {timestamp}',
  'native.ui.package_sha256': 'Package SHA-256',
  'native.ui.extension_name': 'Name: {name}',
  'native.ui.document_types': 'Document types: {types}',
  'native.ui.minimum_platform_api': 'Minimum platform API: {version}',
  'native.ui.platform_compatibility_requirement':
      'Required platform API: {required}. Detected platform API: {detected}.',
  'native.ui.platform_compatibility_blocked':
      'This package requires a newer platform version and cannot be installed here.',
  'native.ui.extension_self_review_blocked':
      'You submitted this candidate. A different authorized administrator must review it.',
  'native.ui.disable_on_device': 'Disable on device',
  'native.ui.activate_on_device': 'Activate on device',

  // Wave 2 native workspace and governed operations.
  'native.wave2.activity_4de06f3f': 'Activity: {v0}',
  'native.wave2.activity_contains_command_identity_revision_and_344d5f9c':
      'Activity contains command identity, revision and operation only. Historical source commands are recovered from retained Host metadata. Cross-record effects before Wave 2 capture were not recorded.',
  'native.wave2.activity_unavailable_offline_or_access_denied_re_91c72b91':
      'Activity unavailable, offline, or access denied. Reconnect and refresh.',
  'native.wave2.add_an_exact_filter_c8bc2ef3': 'Add an exact filter',
  'native.wave2.add_optional_field_ecf829c3': 'Add optional field',
  'native.wave2.administration_unavailable_or_denied_98d6b952':
      'Administration unavailable or denied: {v0}',
  'native.wave2.approve_on_this_windows_host_9fcdd12a':
      'Approve on this Windows Host',
  'native.wave2.archived_bdb86505': 'Archived',
  'native.wave2.backup_policy_draft_d2e5eff3': 'Backup policy draft',
  'native.wave2.cancel_19766ed6': 'Cancel',
  'native.wave2.close_7d9eb7ac': 'Close',
  'native.wave2.company_de4743c8': 'Company',
  'native.wave2.continue_to_local_administrator_approval_9ee72994':
      'Continue to local administrator approval',
  'native.wave2.controlled_database_restore_f25ea9ab':
      'Controlled database restore',
  'native.wave2.copy_csv_e64fbdd5': 'Copy CSV',
  'native.wave2.create_controlled_restore_request_196e4cad':
      'Create controlled restore request',
  'native.wave2.create_records_from_utf_8_csv_maximum_500_rows_h_2a840a66':
      'Create records from UTF-8 CSV. Maximum 500 rows; Host jobs contain at most 25 commands. Existing IDs are never overwritten. Invalid rows are skipped only when you submit the valid preview rows.',
  'native.wave2.create_restore_request_625a0969': 'Create restore request',
  'native.wave2.creating_a_scope_does_not_create_users_permissio_f3b1c038':
      'Creating a scope does not create users, permissions or credential access. Provision access through trusted identity administration.',
  'native.wave2.csv_content_af497e28': 'CSV content',
  'native.wave2.csv_export_current_page_1e618968': 'CSV export: current page',
  'native.wave2.custom_field_identifier_b1bffb4f': 'Custom field identifier',
  'native.wave2.custom_field_label_aac7f6f5': 'Custom field label',
  'native.wave2.customize_metadata_4327cfc6': 'Customize metadata',
  'native.wave2.daily_backup_policy_a4b1fd14': 'Daily backup policy',
  'native.wave2.data_unavailable_or_access_denied_291bc5c5':
      'Data unavailable or access denied: {v0}',
  'native.wave2.default_page_size_1_100_a02b2226': 'Default page size (1-100)',
  'native.wave2.descending_order_d1439cc4': 'Descending order',
  'native.wave2.display_name_2b7f6a84': 'Display name',
  'native.wave2.doctype_label_ad7cd347': 'DocType label',
  'native.wave2.edit_provisional_draft_dc2fefe0': 'Edit provisional draft',
  'native.wave2.enable_daily_backup_e09ac9f1': 'Enable daily backup',
  'native.wave2.every_custom_field_value_constraint_and_permissi_fc9efb40':
      'Every custom field, value, constraint and permission is preserved. Layouts adopt the target release and append custom fields. Preparation does not approve the package. All affected scopes must prepare before independent package approval can activate the release.',
  'native.wave2.exact_retained_backup_name_11163a25':
      'Exact retained backup name',
  'native.wave2.export_current_page_as_csv_b45b4c10':
      'Export current page as CSV',
  'native.wave2.field_type_01f04ff7': 'Field type',
  'native.wave2.filter_value_d9542a27': 'Filter value',
  'native.wave2.host_backup_and_recovery_f9a73bdc': 'Host backup and recovery',
  'native.wave2.host_backup_scheduling_and_recovery_c5ebf39c':
      'Host backup, scheduling and recovery',
  'native.wave2.host_operations_unavailable_offline_or_denied_on_66fad509':
      'Host operations unavailable, offline, or denied. Only a provisional policy draft can be edited.',
  'native.wave2.identifier_9b10587f': 'Identifier',
  'native.wave2.ignore_column_5151f9e5': 'Ignore column',
  'native.wave2.import_csv_b996b0f7': 'Import CSV · {v0}',
  'native.wave2.invalid_migration_step_8bed6ee4':
      'Invalid migration step: {v0}',
  'native.wave2.local_approval_could_not_launch_use_the_installe_6f734747':
      'Local approval could not launch. Use the installed Host operations tool on this Windows Host and inspect its protected journal.',
  'native.wave2.local_delivery_is_unavailable_provision_the_prot_c5a2d565':
      'Local delivery is unavailable. Provision the protected operations directory using the current trusted Host Setup payload.',
  'native.wave2.maintenance_mode_1e322b6f': 'Maintenance mode',
  'native.wave2.maximum_csv_data_rows_1_500_82fe4361':
      'Maximum CSV data rows (1-500)',
  'native.wave2.navigation_icon_0f9ef86b': 'Navigation icon',
  'native.wave2.navigation_order_0_to_10000_cbbe3acf':
      'Navigation order (0 to 10000)',
  'native.wave2.navigation_title_16e6d160': 'Navigation title',
  'native.wave2.new_branch_7f445154': 'New branch',
  'native.wave2.new_company_8bc7f6e6': 'New company',
  'native.wave2.new_provisional_record_f47a13fc': 'New provisional record',
  'native.wave2.next_page_c08ac736': 'Next page',
  'native.wave2.previous_page_s049': 'Previous page',
  'native.wave2.record_list_page_s049': 'Page {v0}',
  'native.wave2.no_manageable_organization_entities_1f26b28a':
      'No manageable organization entities.',
  'native.wave2.no_records_match_this_view_3bec7146':
      'No records match this view.',
  'native.wave2.no_retained_activity_for_this_document_d0203467':
      'No retained activity for this document.',
  'native.wave2.no_retained_operational_requests_in_this_scope_6792bb92':
      'No retained operational requests in this scope.',
  'native.wave2.older_activity_0eed19ab': 'Older activity',
  'native.wave2.open_authorized_document_activity_75b54388':
      'Open authorized document activity',
  'native.wave2.operation_was_not_acknowledged_refresh_before_cr_e3f83598':
      'Operation was not acknowledged. Refresh before creating another request; Host operation IDs prevent duplicate execution.',
  'native.wave2.operational_notice_cbdc54d3': 'Operational notice',
  'native.wave2.organization_administration_02c74fa5':
      'Organization administration',
  'native.wave2.organization_companies_and_branches_741bdfb2':
      'Organization, companies and branches',
  'native.wave2.pause_background_jobs_1cc36002': 'Pause background jobs',
  'native.wave2.pause_new_business_writes_in_this_scope_saved_co_04f166d6':
      'Pause new business writes in this scope. Saved command receipts remain available.',
  'native.wave2.pending_requests_remain_provisional_until_host_a_281c011c':
      'Pending requests remain provisional until Host acknowledgement.',
  'native.wave2.physical_backups_include_the_complete_host_datab_06ca3cd6':
      'Physical backups include the complete Host database. A local administrator must approve this exact policy before scheduling is armed. Changing the policy pauses scheduled execution until approved again.',
  'native.wave2.prepare_atomic_activation_6fb36cd5':
      'Prepare atomic activation',
  'native.wave2.prepare_integrity_and_compatibility_review_789189d3':
      'Prepare integrity and compatibility review',
  'native.wave2.prepare_release_rebase_d4bbd000':
      'Prepare release rebase: {v0}',
  'native.wave2.prepare_restore_plan_32c74e50': 'Prepare restore plan',
  'native.wave2.preview_324b134f': 'Preview',
  'native.wave2.read_headers_cad53df4': 'Read headers',
  'native.wave2.rebase_customization_to_submitted_release_d15da783':
      'Rebase customization to submitted release',
  'native.wave2.rebase_prepared_independent_package_approval_rec_055cb04c':
      'Rebase prepared. Independent package approval rechecks permissions, source revision and target digest.',
  'native.wave2.record_bfdd5106': 'Record',
  'native.wave2.record_id_column_286e88e6': 'Record ID column',
  'native.wave2.refresh_0e916101': 'Refresh',
  'native.wave2.replace_protected_c247301c': 'Replace protected {v0}',
  'native.wave2.request_backup_now_1bdb860a': 'Request backup now',
  'native.wave2.request_policy_activation_2dfc5e36':
      'Request policy activation',
  'native.wave2.restore_this_replaces_the_physical_host_database_fa68b2b9':
      'Restore {v0}. This replaces the physical Host database for every tenant. Current data is preserved separately. The Host remains stopped and requires Recovery Authority reconciliation through trusted Setup. This action cannot be scheduled.',
  'native.wave2.retry_pending_operation_requests_with_their_save_7abc9ef8':
      'Retry pending operation requests with their saved IDs',
  'native.wave2.review_and_approve_locally_5a8ad37c':
      'Review and approve locally',
  'native.wave2.review_release_rebase_47aa1031': 'Review release rebase',
  'native.wave2.review_requests_here_execute_them_using_a_local_9e080352':
      'Review requests here. Execute them using a local profile on the Windows Host computer.',
  'native.wave2.revision_22fc7179': '{v0} | revision {v1}',
  'native.wave2.revision_8f4ec9c5': '{v0} / {v1} / {v2} - revision {v3}{v4}',
  'native.wave2.row_15d860a1': 'Row {v0} · {v1}',
  'native.wave2.save_draft_3de10010': 'Save draft',
  'native.wave2.save_local_draft_960fc7ca': 'Save local draft',
  'native.wave2.save_provisional_policy_1e94e921': 'Save provisional policy',
  'native.wave2.save_with_host_fbe98751': 'Save with Host',
  'native.wave2.saved_changes_remain_a_local_draft_until_the_hos_d77e3ea8':
      'Saved changes remain a local draft until the Host accepts publication. Existing custom fields cannot be removed or changed structurally.',
  'native.wave2.saved_record_view_e2c68077': 'Saved record view',
  'native.wave2.scope_display_name_2c4cbe78': 'Scope display name',
  'native.wave2.search_49c266ba': 'Search',
  'native.wave2.shared_policies_require_host_acceptance_physical_fd11ebef':
      'Shared policies require Host acceptance. Physical operations require a fresh authorized Host offer and independent local Windows administrator approval. No backup, restore or scheduler starts from this page without that approval.',
  'native.wave2.sort_field_e6d34452': 'Sort field',
  'native.wave2.submit_valid_rows_as_host_jobs_e266c3b4':
      'Submit valid rows as Host jobs',
  'native.wave2.target_module_version_for_example_2_0_0_2534fb19':
      'Target module version (for example 2.0.0)',
  'native.wave2.the_current_value_is_hidden_leave_unchecked_to_p_7a471b1e':
      'The current value is hidden. Leave unchecked to preserve it. Checking this box submits a replacement; an empty optional value clears it.',
  'native.wave2.title_7e8cd205': 'Title',
  'native.wave2.type_the_exact_backup_name_to_confirm_4d158aad':
      'Type the exact backup name to confirm',
  'native.wave2.uac_approval_grants_machine_wide_operational_aut_1d42b752':
      'UAC approval grants machine-wide operational authority. Backups quiesce the Host and PostgreSQL. Restores replace the database for all tenants and leave the Host stopped. Review this exact request before continuing.',
  'native.wave2.validate_with_host_30c3751c': 'Validate with Host',
  'native.wave2.completed_job_retention_days':
      'Completed job payload retention days (1-3650)',
  'native.wave2.enter_retention_days': 'Enter 1 to 3650 days',
  'native.wave2.lookup_document_history': 'Look up document history',
  'native.wave2.record_id_including_deleted':
      'Exact record ID, including deleted records',
  'native.wave2.activity_identity':
      '{actor} | {time}\n{command}{target}{historical}',
  'native.wave2.effect_target': ' | effect target',
  'native.wave2.historical_source': ' | historical source',
  'native.wave2.source_command': 'Source command',
  'native.wave2.operation_delivery_status': 'Local operation delivery: {state}',
  'native.wave2.discard_local_retry': 'Discard local retry intent',
  'native.wave2.discard_local_retry_explanation':
      'This removes only the saved retry request on this device. A request already received by the Host remains visible there and expires if it is not approved. This does not cancel or undo a physical operation.',
  'native.wave2.review_record_draft': 'Review provisional record changes',
  'native.wave2.review_record_draft_explanation':
      'Load the current authorized Host revision and review your preserved readable changes. Protected replacements must be entered explicitly again. Fields removed from current metadata are omitted. Saving creates a new provisional command and retains the original receipt; it does not overwrite Host data until accepted.',
  'native.wave2.record_drafts_requiring_review':
      'Record drafts requiring reconciliation',
  'native.wave2.replacement_draft_queued': 'Replacement draft queued',
  'native.wave2.cached_metadata_draft_only':
      'Cached metadata for offline draft editing only. Host publication is required.',
  'native.ui.no_record_changes':
      'No record changes to save. Untouched protected values are preserved.',
  'native.wave2.edit_custom_field_label': 'Edit custom field label',
  'native.wave2.save_reviewed_label': 'Save label in draft',
  'native.wave2.enter_scope_name': 'Enter a scope name',
  'native.wave2.enter_page_size': 'Enter 1 to 100',
  'native.wave2.enter_import_bound': 'Enter 1 to 500',
  'native.wave2.list_columns': 'List columns',
  'native.wave2.form_fields': 'Form fields',
  'native.wave2.detail_fields': 'Detail fields',
  'native.ui.account_cancel': 'Cancel',
  'native.ui.account_change_login_and_lock_ventio':
      'Change login and lock Ventio',
  'native.ui.account_changing_your_login_requires_the_online_host_enter_your_chosen_username_and_current_passwo':
      'Changing your login requires the online Host. Enter your chosen username and current password. All online sessions are invalidated after the change. Existing offline sessions expire within eight hours.',
  'native.ui.account_choose_branch_for_user_permissions':
      'Choose branch for user permissions',
  'native.ui.account_confirm_new_password': 'Confirm new password',
  'native.ui.account_confirm_owner_password': 'Confirm Owner password',
  'native.ui.account_confirm_password': 'Confirm password',
  'native.ui.account_current_password': 'Current password',
  'native.ui.account_current_password_if_already_configured':
      'Current password (if already configured)',
  'native.ui.account_enroll_another_account_or_organization':
      'Enroll another account or organization',
  'native.ui.account_existing_installation_without_an_owner_use_ventio_organization_owner_setup_and_recovery_on':
      'Existing installation without an Owner: use “Ventio Organization Owner setup and recovery” on the Host with Windows administrator authorization. This preserves organization data.',
  'native.ui.account_finish_first_owner_setup': 'Finish first Owner setup',
  'native.ui.account_initialize_migrate_or_recover_an_organization_owner_on_this_host':
      'Initialize, migrate or recover an organization Owner on this Host',
  'native.ui.account_local_host_owner_setup_and_recovery':
      'Local Host Owner setup and recovery',
  'native.ui.account_lock_organization': 'Lock organization',
  'native.ui.account_manage_users_in_branch': 'Manage users in branch',
  'native.ui.account_my_organization_account': 'My organization account',
  'native.ui.account_my_username_and_password': 'My username and password',
  'native.ui.account_new_password': 'New password',
  'native.ui.account_new_password_at_least_15_characters':
      'New password (at least 15 characters)',
  'native.ui.account_organization': 'Organization: {tenant}',
  'native.ui.account_organization_account_login': 'Organization account login',
  'native.ui.account_organization_owner_account_choose_a_username_and_a_password_of_at_least_15_characters':
      'Organization Owner account — choose a username and a password of at least 15 characters.',
  'native.ui.account_organization_sign_in': 'Organization sign in',
  'native.ui.account_remember_me': 'Remember me',
  'native.ui.account_remember_me_hint':
      'Keep this session on this device until it expires. Do not use on shared devices.',
  'native.ui.account_show_password': 'Show password',
  'native.ui.account_hide_password': 'Hide password',
  'native.ui.account_forgot_password': 'Forgot password?',
  'native.ui.account_forgot_password_help':
      'Employees: ask your organization administrator to reset your password. Owners: use Local Host Owner setup and recovery on the Windows Host computer. Password recovery requires access to the Host.',
  'native.ui.account_close_help': 'Close',
  'native.ui.account_owner_password': 'Owner password',
  'native.ui.account_owner_username': 'Owner username',
  'native.ui.local_remember_me': 'Remember me on this device',
  'native.ui.local_remember_me_hint':
      'Stay signed in for 30 days on this Windows account. Use only on a trusted device. Signing out forgets the device.',
  'native.ui.local_remember_session_failed':
      'The saved sign-in could not be updated. Check Local diagnostics and use your password if needed.',
  'native.ui.account_password': 'Password',
  'native.ui.account_revoke_active_sign_in_sessions':
      'Revoke active sign-in sessions',
  'native.ui.account_save_login': 'Save login',
  'native.ui.account_set_username_and_password': 'Set username and password',
  'native.ui.account_sign_in_offline': 'Sign in offline',
  'native.ui.password_policy_title': 'Password policy',
  'native.ui.password_policy_minimum_length':
      'Minimum password length (characters)',
  'native.ui.password_policy_require_uppercase': 'Require an uppercase letter',
  'native.ui.password_policy_require_lowercase': 'Require a lowercase letter',
  'native.ui.password_policy_require_number': 'Require a number',
  'native.ui.password_policy_require_special':
      'Require an ASCII punctuation or symbol character',
  'native.ui.password_policy_weak_warning':
      'A minimum password length below 15 characters is weaker than recommended.',
  'native.ui.password_policy_future_passwords_only':
      'Policy changes apply to new or changed passwords. Existing passwords are not invalidated.',
  'native.ui.password_policy_saved': 'Password policy saved.',
  'native.ui.password_policy_stale':
      'The password policy changed elsewhere. Reload before saving.',
  'native.ui.password_policy_load_failed':
      'The current password policy could not be loaded. Try reloading.',
  'native.ui.password_policy_invalid_length':
      'Enter a whole number from 1 to 1,024.',
  'native.ui.password_policy_expiry_history_deferred':
      'Password expiry and password history are not available.',
  'native.ui.password_policy_location':
      'Settings  >  Security  >  Password Policy',
  'native.ui.password_policy_unsaved_body':
      'Unsaved policy edits will be lost unless you discard them.',
  'native.ui.password_policy_unsaved_title':
      'Password policy has unsaved changes.',
  'native.ui.password_policy_enter_password': 'Enter a password.',
  'native.ui.password_policy_input_too_long':
      'Password must be 1,024 bytes or fewer.',
  'native.ui.password_policy_password_invalid':
      'Password does not meet the current password policy.',
  'native.ui.password_policy_check_failed':
      'The current password policy could not be checked.',
  'native.ui.password_policy_save_failed':
      'The password policy could not be saved.',
  'native.ui.password_policy_reload': 'Reload policy',
  'native.ui.account_sign_in_through_host': 'Sign in',
  'native.ui.account_use_at_least_15_characters_password_changes_revoke_online_sessions_offline_clients_may_ret':
      'Use at least 15 characters. Password changes revoke online sessions; offline clients may retain access until their eight-hour lease expires.',
  'native.ui.account_use_this_organization_s_account_on_an_enrolled_host_or_client_offline_access_expires_eight':
      'Use this organization’s account on an enrolled Host or Client. Offline access is limited to the last verified session expiry. Changes and revocations are checked on reconnect.',
  'native.ui.account_lease_hours': '{hours} hours',
  'native.ui.account_lease_title': 'Organization offline access duration',
  'native.ui.account_lease_hint':
      'Choose 1 to 8 hours. New sign-ins and online refreshes use this limit. Disconnected devices retain their previously issued expiry.',
  'native.ui.account_lease_saved': 'Offline access duration saved.',
  'native.ui.account_lease_failed': 'Unable to save offline access duration.',
  'native.ui.account_username': 'Username',
  'native.ui.product_name': 'Ventio',
  'native.ui.secure_sign_out_retry': 'Retry secure sign out',
  'native.ui.account_sign_in_guidance':
      'Use your organization account to continue.',
  'native.ui.account_offline_access_summary':
      'Offline access is limited to your last verified session.',
  'native.ui.account_device_and_account_setup': 'Device and account setup',
  'native.ui.organization_id_label': 'Organization ID: {tenant}',
  'native.ui.sidebar_preference_save_failed':
      'Sidebar preference could not be saved.',
  'native.ui.navigation_leave_page_title': 'Leave current page?',
  'native.ui.navigation_leave_page_warning':
      'Unsaved changes on this page may be lost.',
  'native.ui.navigation_stay': 'Stay',
  'native.ui.navigation_leave_page': 'Leave page',
  'native.ui.navigation_recheck_failed':
      'Could not verify this page. It has been hidden. Try again.',
  'native.ui.workspace_section_title': 'WORKSPACE',
  'native.ui.account_and_sign_in': 'Account and sign-in',
  'native.ui.sign_out': 'Sign out',
  'native.ui.close_navigation': 'Close navigation',
  'native.ui.hide_navigation': 'Hide navigation',
  'native.ui.open_navigation_keyboard_shortcut': 'Open navigation (Ctrl+B)',
  'native.ui.refresh_workspace': 'Refresh workspace',
  'native.ui.account_menu': 'Account menu',
  'native.ui.no_applications_available': 'No applications available',
  'native.ui.sync_embedded_explanation':
      'Review local operations and Host confirmations.',
  'native.ui.text_pattern': 'Text pattern (optional)',
  'native.ui.safe_pattern_syntax_help':
      'Full match: literals, ., character classes and ?, * or +. Groups and alternation are not supported.',
  'native.ui.invalid_safe_text_pattern':
      'Use a supported pattern up to 128 characters.',
  'native.ui.pattern_mismatch':
      'Enter a value that matches the required pattern.',
  'native.ui.pattern_input_too_long':
      'Use no more than 4,096 characters for this patterned value.',
  'native.ui.cross_field_validation': 'Cross-field validation',
  'native.ui.add_cross_field_rule': 'Add a cross-field rule',
  'native.ui.cross_field_rules_compare_known_fields_without_scripts':
      'Compare compatible fields with a bounded rule. No scripts are evaluated.',
  'native.ui.no_cross_field_rules': 'No cross-field rules are configured.',
  'native.ui.remove_cross_field_rule': 'Remove cross-field rule',
  'native.ui.cross_field_rule_duplicate':
      'That cross-field rule is already present.',
  'native.ui.edit_cross_field_rule': 'Cross-field rule',
  'native.ui.cross_field_rule_needs_compatible_fields':
      'Add two compatible scalar fields before defining a comparison.',
  'native.ui.validation_field': 'Field to validate',
  'native.ui.validation_rule': 'Comparison',
  'native.ui.compared_field': 'Compare with field',
  'native.ui.cross_field_equals': 'This value must equal {otherField}.',
  'native.ui.cross_field_not_equal':
      'This value must differ from {otherField}.',
  'native.ui.cross_field_greater_than':
      'This value must be greater than {otherField}.',
  'native.ui.cross_field_greater_than_or_equal':
      'This value must be at least {otherField}.',
  'native.ui.cross_field_less_than':
      'This value must be less than {otherField}.',
  'native.ui.cross_field_less_than_or_equal':
      'This value must be no greater than {otherField}.',
  'native.ui.local_relationships': 'Relationships',
  'native.ui.local_connect_records_in_this':
      'Connect records in this extension with bounded cardinality and a local delete policy.',
  'native.ui.local_edit_relationship': 'Edit relationship',
  'native.ui.local_remove_relationship': 'Remove relationship',
  'native.ui.local_add_relationship': 'Add relationship',
  'native.ui.local_hierarchy': 'Hierarchy',
  'native.ui.local_choose_one_optional_self':
      'Choose one optional self-reference as the parent field. The maximum depth is limited to 32.',
  'native.ui.local_parent_field': 'Parent field',
  'native.ui.local_no_hierarchy': 'No hierarchy',
  'native.ui.local_maximum_hierarchy_depth': 'Maximum hierarchy depth',
  'native.ui.local_apply': 'Apply',
  'native.ui.local_schema_change_preview': 'Schema change preview',
  'native.ui.local_schema_existing_record_s':
      'Schema {value1} → {value2}. {value3} existing record(s); {value4} record(s) will change.',
  'native.ui.local_changes_blocked': 'Changes blocked:',
  'native.ui.local_apply_changes': 'Apply changes',
  'native.ui.local_manage_relationships': 'Manage relationships',
  'native.ui.local_configure_hierarchy': 'Configure hierarchy',
  'native.ui.local_optional_date_format': 'Optional date format',
  'native.ui.local_use_yyyy_yy_mm': 'Use yyyy, yy-MM, or yyyy-MM-dd.',
  'native.ui.local_sequence_reset_period': 'Sequence reset period',
  'native.ui.local_never': 'Never',
  'native.ui.local_yearly': 'Yearly',
  'native.ui.local_monthly': 'Monthly',
  'native.ui.local_numbering_scope': 'Numbering scope',
  'native.ui.local_doctype': 'Record type',
  'native.ui.local_deleted_number_policy': 'Deleted number policy',
  'native.ui.local_preserve_deleted_numbers': 'Preserve deleted numbers',
  'native.ui.local_reuse_the_latest_deleted':
      'Reuse the latest deleted number when safe',
  'native.ui.local_relationship_id': 'Relationship ID',
  'native.ui.local_target_doctype': 'Target record type',
  'native.ui.local_cardinality': 'Cardinality',
  'native.ui.local_one_to_one': 'One to one',
  'native.ui.local_one_to_many': 'One to many',
  'native.ui.local_many_to_many': 'Many to many',
  'native.ui.local_on_delete': 'On delete',
  'native.ui.local_restrict': 'Restrict',
  'native.ui.local_cascade_links': 'Cascade links',
  'native.ui.local_save_relationship': 'Save relationship',
  'native.ui.local_platform_api': 'Platform API: {value1}',
  'native.ui.local_migration_preview': 'Migration preview',
  'native.ui.local_no_schema_migration_warnings':
      'No schema migration warnings.',
  'native.ui.local_migration_warning': 'Migration warning',
  'native.ui.local_generated_list_and_form':
      '{value1} · generated list and form',
  'native.ui.local_clone_application_definition':
      'Clone application definition',
  'native.ui.local_new_name': 'New name',
  'native.ui.local_new_application_id': 'New application ID',
  'native.ui.local_review_clone': 'Review clone',
  'native.ui.local_review_application_clone': 'Review application clone',
  'native.ui.local_the_new_draft_contains':
      'The new draft contains {value1} DocTypes and {value2} external dependencies. Business records are not copied. {value3}',
  'native.ui.local_create_clone': 'Create clone',
  'native.ui.local_import_customization_overlay':
      'Import customization overlay',
  'native.ui.local_canonical_customization_packag':
      'Canonical customization package JSON',
  'native.ui.local_review_overlay': 'Review overlay',
  'native.ui.local_review_customization_conflicts':
      'Review customization conflicts',
  'native.ui.local_the_overlay_is_compatible':
      'The overlay is compatible with {value1} v{value2}. The base package remains unchanged. Effective DocTypes: {value3}. A field or label conflict prevents import; no overwrite will occur.',
  'native.ui.local_import_overlay': 'Import overlay',
  'native.ui.local_rebase_customization_overlays':
      'Rebase customization overlays?',
  'native.ui.local_each_overlay_will_be':
      'Each overlay will be mapped to the currently installed base package. Conflicts or unsupported field mappings abort the entire rebase and preserve every current overlay.',
  'native.ui.local_rebase_overlays': 'Rebase overlays',
  'native.ui.local_roll_back_application_update':
      'Roll back application update?',
  'native.ui.local_restore_from_to_including':
      'Restore {value1} from {value2} to {value3}, including its saved records and schema. The retained loss window is from {value4} until now. This is available only because no application data changed after the update.',
  'native.ui.local_restore_prior_version_and': 'Restore prior version and data',
  'native.ui.local_uninstall_local_application': 'Uninstall local application?',
  'native.ui.local_v_nrecords_attachments_schema':
      '{value1} · v{value2}\nRecords: {value3}; attachments: {value4}; schema history: {value5}; update recovery points: {value6}.\n\nUninstall removes this application from the local catalog and disables runtime access. Data and application definitions are retained by default. {value7}{value8}',
  'native.ui.local_archive_and_purge_records': 'Archive and purge records…',
  'native.ui.local_uninstall_and_keep_data': 'Uninstall and keep data',
  'native.ui.local_archive_and_purge_application':
      'Archive and purge application records?',
  'native.ui.local_this_irreversible_action_first':
      'This irreversible action first creates and verifies a complete workspace backup, then deletes this application’s business records. Keep the records to uninstall without data loss.',
  'native.ui.local_existing_archive_destination_f':
      'Existing archive destination folder',
  'native.ui.local_keep_data': 'Keep data',
  'native.ui.local_create_verified_backup_and':
      'Create verified backup and purge',
  'native.ui.local_clone_application': 'Clone application',
  'native.ui.local_update_rollback': 'Update rollback',
  'native.ui.local_recovery_point_created':
      'Recovery point {value1} → {value2}, created {value3}.',
  'native.ui.local_no_records_schema_history':
      'No records, schema history or numbering state changed after the update. Review the loss window before restoring the prior version.',
  'native.ui.local_rollback_is_blocked_because':
      'Rollback is blocked because the post-update state changed or has no verified baseline. Current data is preserved. Create and verify a local workspace backup, then reconcile or restore through the Backup and Restore workflow before attempting recovery.',
  'native.ui.local_restore_prior_version': 'Restore prior version',
  'native.ui.local_sha_256': 'SHA-256 · {value1}',
  'native.ui.local_customization_overlays': 'Customization overlays',
  'native.ui.local_overlays_add_permitted_fields':
      'Overlays add permitted fields and presentation metadata without rewriting the installed base package.',
  'native.ui.local_no_customization_overlays': 'No customization overlays',
  'native.ui.local_custom_fields': '{value1} custom fields · {value2}',
  'native.ui.local_export_customization_package':
      'Export customization package',
  'native.ui.local_uninstall': 'Uninstall',
  'native.ui.local_reset_sandbox': 'Reset sandbox?',
  'native.ui.local_this_permanently_deletes_the':
      'This permanently deletes the sandbox application data, records, queue and files, then creates a new empty sandbox.',
  'native.ui.local_reset_sandbox_2': 'Reset sandbox',
  'native.ui.local_delete_sandbox': 'Delete sandbox?',
  'native.ui.local_all_sandbox_data_application':
      'All sandbox data, application packages, records, queue entries and files will be permanently deleted.',
  'native.ui.local_delete_sandbox_2': 'Delete sandbox',
  'native.ui.local_disposable_sandbox': 'Disposable sandbox',
  'native.ui.local_delete_sandbox_and_close': 'Delete sandbox and close',
  'native.ui.local_create_from_application_templa':
      'Create from application template',
  'native.ui.local_template': 'Template',
  'native.ui.local_application_name': 'Application name',
  'native.ui.local_must_be_unique_and': 'Must be unique and reverse DNS style.',
  'native.ui.local_create_editable_draft': 'Create editable draft',
  'native.ui.local_legacy_package_has_no': 'Legacy package has no checksum',
  'native.ui.local_this_older_package_has':
      'This older package has no content checksum. Continue only if you trust its source. A SHA-256 checksum can detect content changes, but it does not authenticate who created a package.',
  'native.ui.local_review_legacy_package': 'Review legacy package',
  'native.ui.local_installed_version': 'Installed version: {value1}',
  'native.ui.local_migration_impact': 'Migration impact',
  'native.ui.local_records_changed':
      '{value1}: {value2} → {value3}; {value4} records, {value5} changed; {value6}',
  'native.ui.local_retry_cleanup': 'Retry cleanup',
  'native.ui.local_create_local_backup': 'Create local backup',
  'native.ui.local_choose_an_existing_local':
      'Choose an existing local folder outside Ventio application data. The backup includes local applications, records, attachments and a verification manifest. Owner credentials are excluded.',
  'native.ui.local_destination_folder_path': 'Destination folder path',
  'native.ui.local_create_and_verify': 'Create and verify',
  'native.ui.local_restore_local_backup': 'Restore local backup',
  'native.ui.local_restoration_runs_before_worksp':
      'Restoration runs before workspace databases open. Choose the verified backup folder; close every Ventio window before using the startup command.',
  'native.ui.local_backup_folder_path': 'Backup folder path',
  'native.ui.local_verify_backup': 'Verify backup',
  'native.ui.local_backup_verified': 'Backup verified',
  'native.ui.local_close_all_ventio_windows':
      'Close all Ventio windows, then run this command from the folder containing ventio_native_client.exe:\n\n{value1}\n\nThe app verifies the backup again and restores both local databases before opening them. Your local owner credentials must be set again after restore.',
  'native.ui.local_start_from_template': 'Start from template',
  'native.ui.local_select': 'Select {value1}',
  'native.ui.local_no_available_local_records': 'No available local records.',
  'native.ui.local_the_relationship_could_not':
      'The relationship could not be saved.',
  'native.ui.local_the_relationship_could_not_2':
      'The relationship could not be removed.',
  'native.ui.local_add_related_record': 'Add related record',
  'native.ui.local_the_record_was_deleted':
      'The record was deleted. Attachment cleanup will retry when the local workspace opens.',
  'native.ui.local_image_preview_is_unavailable':
      'Image preview is unavailable.',
  'native.ui.local_content_integrity_verified_byt':
      'Content integrity verified ({value1} bytes). Export the file to a selected folder to open it in another app.',
  'native.ui.local_exported_to': 'Exported to {value1}.',
  'native.ui.local_remove_attachment': 'Remove attachment?',
  'native.ui.local_remove_from_this_record':
      'Remove {value1} from this record?',
  'native.ui.local_attachments': 'Attachments',
  'native.ui.local_path_to_a_local':
      'Path to a local PDF, PNG, JPEG or text file',
  'native.ui.local_attach_file': 'Attach file',
  'native.ui.local_no_attachments': 'No attachments.',
  'native.ui.local_bytes': '{value1} · {value2} bytes',
  'native.ui.local_read': 'Read',
  'native.ui.local_export': 'Export',
  'native.ui.local_existing_folder_path_for':
      'Existing folder path for explicit export',
  'native.ui.local_workspace_name': 'Workspace name',
  'native.ui.local_owner_name': 'Owner name',
  'native.ui.local_local_diagnostics': 'Local diagnostics',
  'native.ui.local_the_workspace_database_is':
      'The workspace database is protected by your Windows account. Anyone with direct access to your files can still inspect or change local data.',
  'native.ui.local_reset_device_settings': 'Reset device settings?',
  'native.ui.local_device_preferences_will_return':
      'Device preferences will return to their defaults. Stored credentials will be kept.',
  'native.ui.local_reset_settings': 'Reset settings',
  'native.ui.local_system_settings': 'System settings',
  'native.ui.local_device_preferences': 'Device preferences',
  'native.ui.local_theme': 'Theme',
  'native.ui.local_system': 'System',
  'native.ui.local_light': 'Light',
  'native.ui.local_dark': 'Dark',
  'native.ui.local_reset_device_settings_2': 'Reset device settings',
};
