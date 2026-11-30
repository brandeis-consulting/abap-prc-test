"! <p class="shorttext synchronized">Deployment descriptor: Test run job in Standard ABAP</p>
"! BAdI ZAIK_APP_JOB_DEPLOYMENT, filter JOB_CATALOG = ZAJC_PRC_TEST_NAC_RUN_JOB: SU24 values
"! of the application job catalog.
"! Read by installation tools, not used at runtime.
CLASS zcl_prc_test_depl_job_nacrun DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_aik_app_job_deployment.

ENDCLASS.



CLASS zcl_prc_test_depl_job_nacrun IMPLEMENTATION.

  METHOD zif_aik_app_job_deployment~get_descriptor.
    " SU24: start authorization (check only) and ZPRC_RUN create for the application of the runs
    " (checked by ZCL_PRC_RUN_JOB before the run starts)
    result-su24 = VALUE #(
      object = `SAJC` name = `ZAJC_PRC_TEST_NAC_RUN_JOB`
      authorizations = VALUE #(
        ( object = `S_START` okflag = `X` )
        ( object = `ZPRC_RUN` okflag = `Y` fields = VALUE #(
            ( field = `ACTVT`      values = VALUE #( ( `01` ) ) )
            ( field = `ZPRCRUNAPP` values = VALUE #( ( `TEST_RUN` ) ) ) ) ) ) ).
  ENDMETHOD.

ENDCLASS.

