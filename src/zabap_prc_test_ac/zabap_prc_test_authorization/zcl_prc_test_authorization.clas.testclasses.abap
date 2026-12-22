"! Restricts the authorizations of the current user in the test session
CLASS lcl_auth DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    "! Only this one authorization remains for the given object
    CLASS-METHODS restrict
      IMPORTING i_object   TYPE csequence
                i_field    TYPE csequence
                i_value    TYPE csequence
                i_activity TYPE csequence.

    CLASS-METHODS reset.
ENDCLASS.


CLASS lcl_auth IMPLEMENTATION.
  METHOD restrict.
    DATA(authorization) = VALUE cl_aunit_auth_check_types_def=>authorization(
        ( fieldname = i_field fieldvalues = VALUE #( ( lower_value = i_value ) ) )
        ( fieldname = 'ACTVT' fieldvalues = VALUE #( ( lower_value = i_activity ) ) ) ).

    DATA(role) = VALUE cl_aunit_auth_check_types_def=>role_auth_objects(
        ( object = i_object authorizations = VALUE #( ( authorization ) ) ) ).

    DATA(auth_objset) = cl_aunit_authority_check=>create_auth_object_set(
        VALUE #( ( role_authorizations = role
                   users               = VALUE #( ( sy-uname ) ) ) ) ).

    TRY.
        cl_aunit_authority_check=>get_controller( )->restrict_authorizations_to( auth_objset ).
      CATCH cx_abap_auth_check_exception INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Restricting authorizations failed: { error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.

  METHOD reset.
    cl_aunit_authority_check=>get_controller( )->reset( ).
  ENDMETHOD.
ENDCLASS.


"! Processed object BO: precheck (01), update (02), delete (06), resume (16)
"! and privileged mode. Nothing is committed.
CLASS ltc_processed_object DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_allowed       TYPE zprc_process_name VALUE zcl_prc_test_proc_process=>co_process_name.
    CONSTANTS c_factory       TYPE string            VALUE 'ZCL_PRC_TEST_PROC_PROCESS'.
    CONSTANTS c_not_allowed   TYPE zprc_process_name VALUE zcl_prc_test_sim_proc=>co_process_name.
    CONSTANTS c_other_factory TYPE string            VALUE 'ZCL_PRC_TEST_SIM_PROC'.

    METHODS teardown.

    METHODS create_unauthorized FOR TESTING.
    METHODS create_authorized   FOR TESTING.
    METHODS create_privileged   FOR TESTING.
    METHODS trigger_event_unauthorized FOR TESTING.
    METHODS trigger_event_authorized   FOR TESTING.
    METHODS delete_unauthorized FOR TESTING.
    METHODS engine_fields_protected  FOR TESTING.
    METHODS engine_fields_privileged FOR TESTING.
    METHODS delete_authorized   FOR TESTING.
    METHODS resume_unauthorized FOR TESTING.
    METHODS resume_authorized   FOR TESTING.

    "! Creates a processed object in privileged mode (transactional buffer only)
    METHODS _create_privileged
      IMPORTING i_process_name TYPE zprc_process_name
      RETURNING VALUE(r_uuid)  TYPE sysuuid_x16.
ENDCLASS.


CLASS ltc_processed_object IMPLEMENTATION.
  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_auth=>reset( ).
  ENDMETHOD.

  METHOD _create_privileged.
    MODIFY ENTITIES OF zr_prc_processedobjecttp PRIVILEGED
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( processName      = i_process_name
                                             factoryClassName = COND #( WHEN i_process_name = c_allowed
                                                                        THEN c_factory
                                                                        ELSE c_other_factory )
                                             processedObject  = 'AUTH_TEST' ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged create failed' ).
    r_uuid = mapped-processedobject[ 1 ]-uuid.
  ENDMETHOD.

  METHOD create_unauthorized.
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( processName      = c_not_allowed
                                             factoryClassName = c_other_factory
                                             processedObject  = 'AUTH_TEST' ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed)
           REPORTED DATA(reported).

    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Create must fail without ZPRC_PROC 01' ).
    cl_abap_unit_assert=>assert_initial( act = mapped-processedobject
                                         msg = 'No instance expected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-processedobject[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '004'
                                        msg = 'Message ZPRC_PROCESS_MESSAGE/004 expected' ).
  ENDMETHOD.

  METHOD create_authorized.
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( processName      = c_allowed
                                             factoryClassName = c_factory
                                             processedObject  = 'AUTH_TEST' ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Create must succeed with ZPRC_PROC 01' ).
    cl_abap_unit_assert=>assert_not_initial( act = mapped-processedobject
                                             msg = 'Instance expected' ).
  ENDMETHOD.

  METHOD create_privileged.
    " Restricted to display of another process, still created: ZPRC_PROC is in the authorization context
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '03' ).

    cl_abap_unit_assert=>assert_not_initial( act = _create_privileged( c_not_allowed )
                                             msg = 'Privileged create must succeed without authorization' ).
  ENDMETHOD.

  METHOD trigger_event_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE triggerChangedEvent FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Event must fail without ZPRC_PROC 02' ).
  ENDMETHOD.

  METHOD trigger_event_authorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '02' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE triggerChangedEvent FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Event must succeed with ZPRC_PROC 02' ).
  ENDMETHOD.

  METHOD engine_fields_protected.
    " ZPRC_PROC 02 does not allow to rewrite the state, the input data or the mail address
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '02' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           UPDATE FIELDS ( State )
           WITH VALUE #( ( uuid = uuid State = zif_prc_process=>co_finished ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'State must be protected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-processedobject[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '034' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           UPDATE FIELDS ( MailAddress )
           WITH VALUE #( ( uuid = uuid MailAddress = 'auth@test.de' ) )
           FAILED failed.
    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Mail address must be protected' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           UPDATE FIELDS ( PayloadJson )
           WITH VALUE #( ( uuid = uuid PayloadJson = '{}' ) )
           FAILED failed.
    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Input data must be protected' ).
  ENDMETHOD.

  METHOD engine_fields_privileged.
    DATA(uuid) = _create_privileged( c_allowed ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp PRIVILEGED
           ENTITY ProcessedObject
           UPDATE FIELDS ( MailAddress )
           WITH VALUE #( ( uuid = uuid MailAddress = 'auth@test.de' ) )
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged update must succeed' ).
  ENDMETHOD.

  METHOD delete_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Delete must fail without ZPRC_PROC 06' ).
  ENDMETHOD.

  METHOD delete_authorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '06' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Delete must succeed with ZPRC_PROC 06' ).
  ENDMETHOD.

  METHOD resume_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE resumeProcessing
           FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Resume must fail without ZPRC_PROC 16' ).
  ENDMETHOD.

  METHOD resume_authorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_PROC' i_field = 'ZPRCNAME' i_value = c_allowed i_activity = '16' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE resumeProcessing
           FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Resume must succeed with ZPRC_PROC 16' ).
  ENDMETHOD.
ENDCLASS.


"! Processed object BO: an object for a run needs an existing run and ZPRC_RUN 01 for
"! its application, unless the caller is privileged. Nothing is committed.
CLASS ltc_object_of_run DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_process     TYPE zprc_process_name VALUE zcl_prc_test_proc_process=>co_process_name.
    CONSTANTS c_application TYPE zprc_run_app_name VALUE 'ZPRC_AUTH_APP_A'.
    CONSTANTS c_factory     TYPE string            VALUE 'ZCL_PRC_TEST_PROC_PROCESS'.

    DATA mapped   TYPE RESPONSE FOR MAPPED EARLY zr_prc_processedobjecttp.
    DATA failed   TYPE RESPONSE FOR FAILED EARLY zr_prc_processedobjecttp.
    DATA reported TYPE RESPONSE FOR REPORTED EARLY zr_prc_processedobjecttp.

    METHODS teardown.

    METHODS run_authorized   FOR TESTING.
    METHODS run_unauthorized FOR TESTING.
    METHODS run_unknown      FOR TESTING.
    METHODS run_privileged   FOR TESTING.

    "! Creates a run in privileged mode (transactional buffer only)
    METHODS _create_run RETURNING VALUE(r_uuid) TYPE sysuuid_x16.

    "! ZPRC_PROC 01 for the process and ZPRC_RUN with the given activity for the application
    METHODS _restrict IMPORTING i_run_activity TYPE csequence.

    METHODS _create_object IMPORTING i_run_uuid TYPE sysuuid_x16.
    METHODS _assert_rejected.
ENDCLASS.


CLASS ltc_object_of_run IMPLEMENTATION.
  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_auth=>reset( ).
  ENDMETHOD.

  METHOD _create_run.
    MODIFY ENTITIES OF zr_prc_runtp PRIVILEGED
           ENTITY Run
           CREATE FIELDS ( ApplicationName JobName )
           WITH VALUE #( ( %cid = 'RUN' ApplicationName = c_application JobName = 'AUTH_TEST' ) )
           MAPPED DATA(mapped_run)
           FAILED DATA(failed_run).

    cl_abap_unit_assert=>assert_initial( act = failed_run
                                         msg = 'Privileged create of the run failed' ).
    r_uuid = mapped_run-run[ 1 ]-uuid.
  ENDMETHOD.

  METHOD _restrict.
    DATA(role) = VALUE cl_aunit_auth_check_types_def=>role_auth_objects(
        ( object         = 'ZPRC_PROC'
          authorizations = VALUE #( ( VALUE #(
              ( fieldname = 'ZPRCNAME' fieldvalues = VALUE #( ( lower_value = c_process ) ) )
              ( fieldname = 'ACTVT'    fieldvalues = VALUE #( ( lower_value = '01' ) ) ) ) ) ) )
        ( object         = 'ZPRC_RUN'
          authorizations = VALUE #( ( VALUE #(
              ( fieldname = 'ZPRCRUNAPP' fieldvalues = VALUE #( ( lower_value = c_application ) ) )
              ( fieldname = 'ACTVT'      fieldvalues = VALUE #( ( lower_value = i_run_activity ) ) ) ) ) ) ) ).

    TRY.
        cl_aunit_authority_check=>get_controller( )->restrict_authorizations_to(
            cl_aunit_authority_check=>create_auth_object_set(
                VALUE #( ( role_authorizations = role
                           users               = VALUE #( ( sy-uname ) ) ) ) ) ).
      CATCH cx_abap_auth_check_exception INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Restricting authorizations failed: { error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.

  METHOD _create_object.
    MODIFY ENTITIES OF zr_prc_processedobjecttp
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( processName      = c_process
                                             factoryClassName = c_factory
                                             processedObject  = 'AUTH_TEST'
                                             runUUID          = i_run_uuid ) ) )
           MAPPED mapped
           FAILED failed
           REPORTED reported.
  ENDMETHOD.

  METHOD _assert_rejected.
    cl_abap_unit_assert=>assert_not_initial( act = failed-processedobject
                                             msg = 'Create must fail for this run' ).
    cl_abap_unit_assert=>assert_initial( act = mapped-processedobject
                                         msg = 'No instance expected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-processedobject[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '031'
                                        msg = 'Message ZPRC_PROCESS_MESSAGE/031 expected' ).
  ENDMETHOD.

  METHOD run_authorized.
    " The run is only in the transactional buffer: run and object may be created in one LUW
    DATA(run_uuid) = _create_run( ).
    _restrict( '01' ).

    _create_object( run_uuid ).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Create must succeed with ZPRC_RUN 01' ).
    cl_abap_unit_assert=>assert_not_initial( act = mapped-processedobject
                                             msg = 'Instance expected' ).
  ENDMETHOD.

  METHOD run_unauthorized.
    DATA(run_uuid) = _create_run( ).
    " Display (03) is not enough
    _restrict( '03' ).

    _create_object( run_uuid ).

    _assert_rejected( ).
  ENDMETHOD.

  METHOD run_unknown.
    _restrict( '01' ).

    _create_object( xco_cp=>uuid( )->value ).

    _assert_rejected( ).
  ENDMETHOD.

  METHOD run_privileged.
    " A privileged caller checks the run itself
    DATA(run_uuid) = _create_run( ).
    _restrict( '03' ).

    MODIFY ENTITIES OF zr_prc_processedobjecttp PRIVILEGED
           ENTITY ProcessedObject
           EXECUTE createProcessedObject
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( processName      = c_process
                                             factoryClassName = c_factory
                                             processedObject  = 'AUTH_TEST'
                                             runUUID          = run_uuid ) ) )
           MAPPED mapped
           FAILED failed.

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged create must succeed without ZPRC_RUN 01' ).
    cl_abap_unit_assert=>assert_not_initial( act = mapped-processedobject
                                             msg = 'Instance expected' ).
  ENDMETHOD.
ENDCLASS.


"! Run BO: precheck (01) for create and initiateRun, update and
"! triggerChangedEvent (02), delete (06) and privileged mode. Nothing is committed.
CLASS ltc_run DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_allowed     TYPE zprc_run_app_name VALUE 'ZPRC_AUTH_APP_A'.
    CONSTANTS c_not_allowed TYPE zprc_run_app_name VALUE 'ZPRC_AUTH_APP_B'.

    METHODS teardown.

    METHODS create_unauthorized        FOR TESTING.
    METHODS create_authorized          FOR TESTING.
    METHODS create_privileged          FOR TESTING.
    METHODS initiate_unauthorized      FOR TESTING.
    METHODS update_unauthorized        FOR TESTING.
    METHODS update_authorized          FOR TESTING.
    METHODS trigger_event_unauthorized FOR TESTING.
    METHODS engine_fields_protected    FOR TESTING.
    METHODS engine_fields_on_create    FOR TESTING.
    METHODS engine_fields_privileged   FOR TESTING.
    METHODS parameters_protected       FOR TESTING.
    METHODS delete_unauthorized        FOR TESTING.
    METHODS delete_authorized          FOR TESTING.

    "! Creates a run in privileged mode (transactional buffer only)
    METHODS _create_privileged
      IMPORTING i_application_name TYPE zprc_run_app_name
      RETURNING VALUE(r_uuid)      TYPE sysuuid_x16.
ENDCLASS.


CLASS ltc_run IMPLEMENTATION.
  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_auth=>reset( ).
  ENDMETHOD.

  METHOD _create_privileged.
    MODIFY ENTITIES OF zr_prc_runtp PRIVILEGED
           ENTITY Run
           CREATE FIELDS ( ApplicationName JobName )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = i_application_name JobName = 'AUTH_TEST' ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged create failed' ).
    r_uuid = mapped-run[ 1 ]-uuid.
  ENDMETHOD.

  METHOD create_unauthorized.
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           CREATE FIELDS ( ApplicationName JobName )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = c_not_allowed JobName = 'AUTH_TEST' ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed)
           REPORTED DATA(reported).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Create must fail without ZPRC_RUN 01' ).
    cl_abap_unit_assert=>assert_initial( act = mapped-run
                                         msg = 'No instance expected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-run[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '003'
                                        msg = 'Message ZPRC_PROCESS_MESSAGE/003 expected' ).
  ENDMETHOD.

  METHOD create_authorized.
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           CREATE FIELDS ( ApplicationName JobName )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = c_allowed JobName = 'AUTH_TEST' ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Create must succeed with ZPRC_RUN 01' ).
    cl_abap_unit_assert=>assert_not_initial( act = mapped-run
                                             msg = 'Instance expected' ).
  ENDMETHOD.

  METHOD create_privileged.
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '03' ).

    cl_abap_unit_assert=>assert_not_initial( act = _create_privileged( c_not_allowed )
                                             msg = 'Privileged create must succeed without authorization' ).
  ENDMETHOD.

  METHOD initiate_unauthorized.
    " Only the negative case: a successful initiateRun registers a job for the save phase
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           EXECUTE initiateRun
           FROM VALUE #( ( %cid   = 'CID'
                           %param = VALUE #( applicationName    = c_not_allowed
                                             jobName            = 'AUTH_TEST'
                                             jobTemplateName    = 'AUTH_TEST'
                                             selectOptionString = '[]' ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed)
           REPORTED DATA(reported).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'initiateRun must fail without ZPRC_RUN 01' ).
    cl_abap_unit_assert=>assert_initial( act = mapped-run
                                         msg = 'No instance expected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-run[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '003'
                                        msg = 'Message ZPRC_PROCESS_MESSAGE/003 expected' ).
  ENDMETHOD.

  METHOD update_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           UPDATE FIELDS ( JobName )
           WITH VALUE #( ( uuid = uuid JobName = 'CHANGED' ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Update must fail without ZPRC_RUN 02' ).
  ENDMETHOD.

  METHOD update_authorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '02' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           UPDATE FIELDS ( JobName )
           WITH VALUE #( ( uuid = uuid JobName = 'CHANGED' ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Update must succeed with ZPRC_RUN 02' ).
  ENDMETHOD.

  METHOD engine_fields_protected.
    " ZPRC_RUN 02 does not allow to rewrite the status or the creator
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '02' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           UPDATE FIELDS ( ExecutionStatus )
           WITH VALUE #( ( uuid = uuid ExecutionStatus = zif_prc_run=>co_execution_status-finished ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Status must be protected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-run[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '034' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           UPDATE FIELDS ( CreatedBy )
           WITH VALUE #( ( uuid = uuid CreatedBy = 'SOMEBODY' ) )
           FAILED failed.
    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Creator must be protected' ).
  ENDMETHOD.

  METHOD engine_fields_on_create.
    " ZPRC_RUN 01 does not allow to create a run in the name of somebody else
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '01' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           CREATE FIELDS ( ApplicationName CreatedBy )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = c_allowed CreatedBy = 'SOMEBODY' ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Creator must be protected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-run[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '034' ).
  ENDMETHOD.

  METHOD engine_fields_privileged.
    " The run job writes them in privileged mode
    MODIFY ENTITIES OF zr_prc_runtp PRIVILEGED
           ENTITY Run
           CREATE FIELDS ( ApplicationName CreatedBy )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = c_allowed CreatedBy = sy-uname ) )
           CREATE BY \_Parameter FIELDS ( ParameterName )
           WITH VALUE #( ( %cid_ref = 'CID' %target = VALUE #( ( %cid = 'PAR' ParameterName = 'S_ID' ) ) ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged create must succeed' ).

    MODIFY ENTITIES OF zr_prc_runtp PRIVILEGED
           ENTITY Run
           UPDATE FIELDS ( ExecutionStatus )
           WITH VALUE #( ( uuid            = mapped-run[ 1 ]-uuid
                           ExecutionStatus = zif_prc_run=>co_execution_status-finished ) )
           FAILED failed.
    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged update must succeed' ).
  ENDMETHOD.

  METHOD parameters_protected.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '02' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           CREATE BY \_Parameter FIELDS ( ParameterName )
           WITH VALUE #( ( uuid = uuid %target = VALUE #( ( %cid = 'PAR' ParameterName = 'S_ID' ) ) ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    cl_abap_unit_assert=>assert_not_initial( act = failed-runparameter
                                             msg = 'Parameters must be protected' ).
    cl_abap_unit_assert=>assert_equals( act = reported-runparameter[ 1 ]-%msg->if_t100_message~t100key-msgno
                                        exp = '034' ).
  ENDMETHOD.

  METHOD trigger_event_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           EXECUTE triggerChangedEvent
           FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'triggerChangedEvent must fail without ZPRC_RUN 02' ).
  ENDMETHOD.

  METHOD delete_unauthorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '03' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Delete must fail without ZPRC_RUN 06' ).
  ENDMETHOD.

  METHOD delete_authorized.
    DATA(uuid) = _create_privileged( c_allowed ).
    lcl_auth=>restrict( i_object = 'ZPRC_RUN' i_field = 'ZPRCRUNAPP' i_value = c_allowed i_activity = '06' ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Delete must succeed with ZPRC_RUN 06' ).
  ENDMETHOD.
ENDCLASS.


"! Run BO, delete of a run with processed objects: the objects go with the run, so
"! ZPRC_PROC 06 is needed for each of their processes besides ZPRC_RUN 06.
"! The objects come from an SQL test double; nothing is committed.
CLASS ltc_run_with_objects DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_application TYPE zprc_run_app_name VALUE 'ZPRC_AUTH_APP_A'.
    CONSTANTS c_process_a   TYPE zprc_process_name VALUE 'ZPRC_AUTH_TEST_A'.
    CONSTANTS c_process_b   TYPE zprc_process_name VALUE 'ZPRC_AUTH_TEST_B'.

    CLASS-DATA environment TYPE REF TO if_osql_test_environment.

    CLASS-METHODS class_setup.
    CLASS-METHODS class_teardown.
    METHODS setup.
    METHODS teardown.

    METHODS delete_without_process_06 FOR TESTING.
    METHODS delete_with_process_06    FOR TESTING.

    "! Creates a run in privileged mode (transactional buffer only) with one
    "! processed object of each test process in the SQL test double
    METHODS _create_run_with_objects RETURNING VALUE(r_uuid) TYPE sysuuid_x16.

    "! Only ZPRC_RUN 06 for the application and ZPRC_PROC 06 for the given processes remain
    METHODS _restrict IMPORTING i_processes TYPE string_table.
ENDCLASS.


CLASS ltc_run_with_objects IMPLEMENTATION.
  METHOD class_setup.
    environment = cl_osql_test_environment=>create( i_dependency_list = VALUE #( ( 'ZPRC_PROC_OBJECT' ) ) ).
  ENDMETHOD.

  METHOD class_teardown.
    environment->destroy( ).
  ENDMETHOD.

  METHOD setup.
    environment->clear_doubles( ).
  ENDMETHOD.

  METHOD teardown.
    ROLLBACK ENTITIES.
    lcl_auth=>reset( ).
  ENDMETHOD.

  METHOD _create_run_with_objects.
    MODIFY ENTITIES OF zr_prc_runtp PRIVILEGED
           ENTITY Run
           CREATE FIELDS ( ApplicationName JobName )
           WITH VALUE #( ( %cid = 'CID' ApplicationName = c_application JobName = 'AUTH_TEST' ) )
           MAPPED DATA(mapped)
           FAILED DATA(failed).
    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Privileged create failed' ).
    r_uuid = mapped-run[ 1 ]-uuid.

    DATA objects TYPE STANDARD TABLE OF zprc_proc_object WITH EMPTY KEY.
    objects = VALUE #( ( uuid = '000000000000000000000000000000A1' run_uuid = r_uuid process_name = c_process_a )
                       ( uuid = '000000000000000000000000000000B1' run_uuid = r_uuid process_name = c_process_b ) ).
    environment->insert_test_data( objects ).
  ENDMETHOD.

  METHOD _restrict.
    DATA(run_authorization) = VALUE cl_aunit_auth_check_types_def=>authorization(
        ( fieldname = 'ZPRCRUNAPP' fieldvalues = VALUE #( ( lower_value = c_application ) ) )
        ( fieldname = 'ACTVT'      fieldvalues = VALUE #( ( lower_value = '06' ) ) ) ).
    DATA(process_authorization) = VALUE cl_aunit_auth_check_types_def=>authorization(
        ( fieldname = 'ZPRCNAME' fieldvalues = VALUE #( FOR p IN i_processes ( lower_value = p ) ) )
        ( fieldname = 'ACTVT'    fieldvalues = VALUE #( ( lower_value = '06' ) ) ) ).

    DATA(role) = VALUE cl_aunit_auth_check_types_def=>role_auth_objects(
        ( object = 'ZPRC_RUN'  authorizations = VALUE #( ( run_authorization ) ) )
        ( object = 'ZPRC_PROC' authorizations = VALUE #( ( process_authorization ) ) ) ).

    DATA(auth_objset) = cl_aunit_authority_check=>create_auth_object_set(
        VALUE #( ( role_authorizations = role
                   users               = VALUE #( ( sy-uname ) ) ) ) ).
    TRY.
        cl_aunit_authority_check=>get_controller( )->restrict_authorizations_to( auth_objset ).
      CATCH cx_abap_auth_check_exception INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = |Restricting authorizations failed: { error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.

  METHOD delete_without_process_06.
    DATA(uuid) = _create_run_with_objects( ).
    _restrict( VALUE #( ( CONV #( c_process_a ) ) ) ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_not_initial( act = failed-run
                                             msg = 'Delete must fail without ZPRC_PROC 06 for every process of the run' ).
  ENDMETHOD.

  METHOD delete_with_process_06.
    DATA(uuid) = _create_run_with_objects( ).
    _restrict( VALUE #( ( CONV #( c_process_a ) ) ( CONV #( c_process_b ) ) ) ).

    MODIFY ENTITIES OF zr_prc_runtp
           ENTITY Run
           DELETE FROM VALUE #( ( uuid = uuid ) )
           FAILED DATA(failed).

    cl_abap_unit_assert=>assert_initial( act = failed
                                         msg = 'Delete must succeed with ZPRC_RUN 06 and ZPRC_PROC 06 for its processes' ).
  ENDMETHOD.
ENDCLASS.


"! DCL of the runs: only runs of authorized applications are visible
CLASS ltc_dcl_run DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CLASS-DATA environment TYPE REF TO if_cds_test_environment.

    CLASS-METHODS class_setup.
    CLASS-METHODS class_teardown.
    METHODS setup.

    METHODS only_authorized_application FOR TESTING.
    METHODS no_authorization_no_runs    FOR TESTING.

    METHODS _enable_access_control
      IMPORTING i_application_name TYPE csequence
                i_activity         TYPE csequence.
ENDCLASS.


CLASS ltc_dcl_run IMPLEMENTATION.
  METHOD class_setup.
    " The base view of all run views, it reads ZPRC_RUN directly
    environment = cl_cds_test_environment=>create( i_for_entity = 'ZI_PRC_RUN' ).
  ENDMETHOD.

  METHOD class_teardown.
    environment->destroy( ).
  ENDMETHOD.

  METHOD setup.
    environment->clear_doubles( ).
    environment->get_access_control_double( )->disable_access_control( ).

    DATA lt_run TYPE STANDARD TABLE OF zprc_run WITH EMPTY KEY.
    lt_run = VALUE #( ( uuid = '000000000000000000000000000000A1' app_name = 'ZPRC_AUTH_APP_A' )
                      ( uuid = '000000000000000000000000000000B1' app_name = 'ZPRC_AUTH_APP_B' ) ).
    environment->insert_test_data( lt_run ).
  ENDMETHOD.

  METHOD _enable_access_control.
    environment->get_access_control_double( )->enable_access_control(
        cl_cds_test_data=>create_access_control_data(
            VALUE #( ( object         = 'ZPRC_RUN'
                       authorizations = VALUE #(
                           ( VALUE #( ( fieldname   = 'ZPRCRUNAPP'
                                        fieldvalues = VALUE #( ( lower_value = i_application_name ) ) )
                                      ( fieldname   = 'ACTVT'
                                        fieldvalues = VALUE #( ( lower_value = i_activity ) ) ) ) ) ) ) ) ) ).
  ENDMETHOD.

  METHOD only_authorized_application.
    _enable_access_control( i_application_name = 'ZPRC_AUTH_APP_A' i_activity = '03' ).

    " All rows of the CDS test double: the access control is what restricts them
    SELECT ApplicationName FROM zi_prc_run INTO TABLE @DATA(lt_result). "#EC CI_NOWHERE

    cl_abap_unit_assert=>assert_equals( act = lines( lt_result )
                                        exp = 1
                                        msg = 'Only the run of the authorized application expected' ).
    cl_abap_unit_assert=>assert_equals( act = lt_result[ 1 ]-ApplicationName
                                        exp = 'ZPRC_AUTH_APP_A'
                                        msg = 'Wrong application' ).
  ENDMETHOD.

  METHOD no_authorization_no_runs.
    " Delete (06) does not grant display (03)
    _enable_access_control( i_application_name = 'ZPRC_AUTH_APP_A' i_activity = '06' ).

    " All rows of the CDS test double: the access control is what restricts them
    SELECT ApplicationName FROM zi_prc_run INTO TABLE @DATA(lt_result). "#EC CI_NOWHERE

    cl_abap_unit_assert=>assert_initial( act = lt_result
                                         msg = 'No run expected without ZPRC_RUN 03' ).
  ENDMETHOD.
ENDCLASS.


"! DCL of the step counter: only objects of authorized processes are counted
CLASS ltc_dcl_object_aggregate DEFINITION FINAL FOR TESTING
  DURATION SHORT RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CLASS-DATA environment TYPE REF TO if_cds_test_environment.

    CLASS-METHODS class_setup.
    CLASS-METHODS class_teardown.
    METHODS setup.

    METHODS only_authorized_process   FOR TESTING.
    METHODS no_authorization_no_count FOR TESTING.

    METHODS _enable_access_control
      IMPORTING i_process_name TYPE csequence
                i_activity     TYPE csequence.
ENDCLASS.


CLASS ltc_dcl_object_aggregate IMPLEMENTATION.
  METHOD class_setup.
    " The access control reads the process name over an association
    environment = cl_cds_test_environment=>create( i_for_entity      = 'ZI_PRC_PROCESSEDOBJECTAGGR'
                                                   test_associations = 'X' ).
  ENDMETHOD.

  METHOD class_teardown.
    environment->destroy( ).
  ENDMETHOD.

  METHOD setup.
    environment->clear_doubles( ).
    environment->get_access_control_double( )->disable_access_control( ).

    DATA lt_object TYPE STANDARD TABLE OF zi_prc_processedobject WITH EMPTY KEY.
    lt_object = VALUE #( ( UUID = '000000000000000000000000000000A1' ProcessName = 'ZPRC_AUTH_PROC_A' )
                         ( UUID = '000000000000000000000000000000B1' ProcessName = 'ZPRC_AUTH_PROC_B' ) ).
    environment->insert_test_data( lt_object ).

    DATA lt_step TYPE STANDARD TABLE OF zr_prc_processedstep WITH EMPTY KEY.
    lt_step = VALUE #( StartState = 'START'
                       ( StepUUID            = '00000000000000000000000000000A11'
                         ProcessedObjectUUID = '000000000000000000000000000000A1'
                         EndState            = 'CHECKED' )
                       ( StepUUID            = '00000000000000000000000000000A12'
                         ProcessedObjectUUID = '000000000000000000000000000000A1'
                         EndState            = 'FINISHED' )
                       ( StepUUID            = '00000000000000000000000000000B11'
                         ProcessedObjectUUID = '000000000000000000000000000000B1'
                         EndState            = 'FINISHED' ) ).
    environment->insert_test_data( lt_step ).
  ENDMETHOD.

  METHOD _enable_access_control.
    environment->get_access_control_double( )->enable_access_control(
        cl_cds_test_data=>create_access_control_data(
            VALUE #( ( object         = 'ZPRC_PROC'
                       authorizations = VALUE #(
                           ( VALUE #( ( fieldname   = 'ZPRCNAME'
                                        fieldvalues = VALUE #( ( lower_value = i_process_name ) ) )
                                      ( fieldname   = 'ACTVT'
                                        fieldvalues = VALUE #( ( lower_value = i_activity ) ) ) ) ) ) ) ) ) ).
  ENDMETHOD.

  METHOD only_authorized_process.
    _enable_access_control( i_process_name = 'ZPRC_AUTH_PROC_A' i_activity = '03' ).

    " All rows of the CDS test double: the access control is what restricts them
    SELECT ProcessedObjectUUID, StepCounter FROM zi_prc_processedobjectaggr INTO TABLE @DATA(lt_result). "#EC CI_NOWHERE

    cl_abap_unit_assert=>assert_equals( act = lines( lt_result )
                                        exp = 1
                                        msg = 'Only the object of the authorized process expected' ).
    cl_abap_unit_assert=>assert_equals( act = lt_result[ 1 ]-ProcessedObjectUUID
                                        exp = CONV sysuuid_x16( '000000000000000000000000000000A1' )
                                        msg = 'Wrong object' ).
    cl_abap_unit_assert=>assert_equals( act = lt_result[ 1 ]-StepCounter
                                        exp = 2
                                        msg = 'The access control must not change the count' ).
  ENDMETHOD.

  METHOD no_authorization_no_count.
    " Delete (06) does not grant display (03)
    _enable_access_control( i_process_name = 'ZPRC_AUTH_PROC_A' i_activity = '06' ).

    " All rows of the CDS test double: the access control is what restricts them
    SELECT ProcessedObjectUUID FROM zi_prc_processedobjectaggr INTO TABLE @DATA(lt_result). "#EC CI_NOWHERE

    cl_abap_unit_assert=>assert_initial( act = lt_result
                                         msg = 'No object expected without ZPRC_PROC 03' ).
  ENDMETHOD.
ENDCLASS.
