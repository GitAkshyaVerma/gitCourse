WITH estim AS
(SELECT /*+ MATERIALIZE */ * FROM (
    SELECT DISTINCT client_claim_number, co_cd, created_dt, src_created_dt,
           supplement_number, commit_date,
           first_value(action) OVER(PARTITION BY client_claim_number, co_cd,
               supplement_number ORDER BY action_date DESC) last_action
    FROM task.estimate
    WHERE src_created_dt BETWEEN sysdate - 30 AND sysdate - 2
)
    WHERE LAST_ACTION <> 'D'),
wc AS
(SELECT /*+ LEADING(e t d) USE_HASH(t) USE_HASH(d) */
    t.*,
    d.vendor_src,
    min(t.created_dt) OVER(PARTITION BY t.co_cd, t.client_claim_number,
        t.supplement_number, t.commit_date, t.claim_exposure_id) min_created_dt,
    first_value(t.action) OVER(PARTITION BY t.client_claim_number, t.co_cd,
        t.supplement_number, t.commit_date, t.claim_exposure_id
        ORDER BY t.action_date DESC) last_action,
    ROW_NUMBER() OVER(PARTITION BY t.co_cd, t.client_claim_number,
        t.supplement_number, t.commit_date, t.claim_exposure_id
        ORDER BY t.correction_number DESC, t.action_date DESC) rn
FROM estim e
INNER JOIN task.estimate t
    ON t.client_claim_number = e.client_claim_number
    AND t.co_cd = e.co_cd
    AND t.commit_date = e.commit_date
INNER JOIN task.documents d
    ON t.co_cd = d.co_cd
    AND t.document_id = d.document_id
WHERE d.co_cd <> 'QF'
    AND t.src_created_dt > sysdate - 1825),
temp AS
(SELECT DISTINCT co_cd,
    document_id,
    commit_date,
    client_estimate_id,
    client_claim_number,
    supplement_number,
    vin,
    TRUNC(date_of_loss) loss_dt,
    shop_co_cd,
    shop_org_cd,
    created_dt,
    vendor_src,
    claim_id,
    CLAIM_EXPOSURE_ID,
    correction_number,
    last_action
FROM wc
WHERE wc.rn = 1
    AND min_created_dt >= sysdate - 30
    AND NOT EXISTS
    (SELECT 'Not in EPW_MIE'
        FROM EPW_claim e
        WHERE E.EXPOSURE_ID = WC.CLAIM_EXPOSURE_ID
        AND E.DOCUMENT_ID = (CASE
            WHEN nvl(correction_nbr, 0) > nvl(correction_number, 0) AND
                e.load_dt >= trunc(sysdate - 1) THEN
                E.DOCUMENT_ID
            ELSE
                wc.DOCUMENT_ID
            END)
    ))
SELECT co_cd,
    document_id,
    client_estimate_id,
    client_claim_number,
    supplement_number,
    vin,
    loss_dt,
    shop_co_cd,
    shop_org_cd,
    created_dt,
    vendor_src,
    claim_id,
    CLAIM_EXPOSURE_ID,
    commit_date
FROM temp wc
WHERE NOT EXISTS
(SELECT 'Not in EPW_MIE'
    FROM EPW_claim e
    WHERE est_id = wc.client_estimate_id
    AND SPLMT_NUM = wc.supplement_number
    AND CO_CD = wc.co_cd
    AND est_commit_dt = commit_date
);
