// Hospital outbreak tracing: example queries. Run load.cypher first.

// Sanity check after loading: expect 8 patients, 11 stays, 4 wards, 11 beds, 3 results, 7 OVERLAPS relationships
MATCH (p:Patient) WITH count(p) AS patients
MATCH (s:Stay) WITH patients, count(s) AS stays
MATCH (w:Ward) WITH patients, stays, count(w) AS wards
MATCH (b:Bed) WITH patients, stays, wards, count(b) AS beds
MATCH (r:MicrobiologyResult) WITH patients, stays, wards, beds, count(r) AS results
MATCH ()-[o:OVERLAPS]->() RETURN patients, stays, wards, beds, results, count(o) AS overlapRelationships;

// Which patient is the index case, and when does their exposure window start?
// Work backwards from the positive results to the index case: the earliest positive CPE result.
// The exposure window is a 7-day look-back from specimen collection (an illustrative rule).
MATCH (idx:Patient)-[:HAS_RESULT]->(r:MicrobiologyResult:Positive)
      -[:TESTED_FOR]->(o:Organism {code: 'CPE'})
RETURN idx.patientId AS indexCase,
       o.name AS organism,
       r.collectedAt AS specimenCollected,
       r.collectedAt - duration({days: 7}) AS exposureWindowStart
ORDER BY specimenCollected
LIMIT 1;

// Who shared a ward with the index case, at the same time, inside the exposure window?
MATCH (idx:Patient)-[:HAS_RESULT]->(r:MicrobiologyResult:Positive)
      -[:TESTED_FOR]->(:Organism {code: 'CPE'})
WITH idx, r ORDER BY r.collectedAt LIMIT 1
WITH idx, r.collectedAt - duration({days: 7}) AS windowStart
MATCH (idx)-[:HAD_STAY]->(:Stay)-[o:OVERLAPS]-(:Stay)<-[:HAD_STAY]-(c:Patient)
WHERE o.overlapEnd >= windowStart
RETURN c.patientId AS contact,
       o.ward AS ward,
       o.overlapStart AS sharedFrom,
       o.overlapEnd AS sharedTo
ORDER BY sharedFrom;

// Who was exposed indirectly, through a chain of transfers?
// Step 1: the index case overlaps a direct contact (s1).
// Step 2: that contact, now or after later transfers (NEXT_STAY), overlaps someone else.
// Time rule: the second overlap must end no earlier than the first one began,
// so the direct contact was already exposed when they met the second patient.
MATCH (idx:Patient)-[:HAS_RESULT]->(r:MicrobiologyResult:Positive)
      -[:TESTED_FOR]->(:Organism {code: 'CPE'})
WITH idx, r ORDER BY r.collectedAt LIMIT 1
WITH idx, r.collectedAt - duration({days: 7}) AS windowStart
MATCH (idx)-[:HAD_STAY]->(:Stay)-[d:OVERLAPS]-(:Stay)<-[:HAD_STAY]-(directPatient:Patient)
WHERE d.overlapEnd >= windowStart
WITH idx, windowStart, collect(DISTINCT directPatient) AS directContacts
MATCH (idx)-[:HAD_STAY]->(:Stay)-[o1:OVERLAPS]-(s1:Stay)<-[:HAD_STAY]-(c1:Patient)
WHERE o1.overlapEnd >= windowStart
MATCH (s1)-[:NEXT_STAY*0..3]->(:Stay)-[o2:OVERLAPS]-(:Stay)<-[:HAD_STAY]-(c2:Patient)
WHERE o2.overlapEnd >= o1.overlapStart
  AND c2 <> idx
  AND NOT c2 IN directContacts
RETURN DISTINCT c2.patientId AS indirectContact,
       c1.patientId AS exposedVia,
       o2.ward AS ward,
       o2.overlapStart AS sharedFrom,
       o2.overlapEnd AS sharedTo
ORDER BY sharedFrom;

// Which wards need attention first? Count direct contacts per ward.
MATCH (idx:Patient)-[:HAS_RESULT]->(r:MicrobiologyResult:Positive)
      -[:TESTED_FOR]->(:Organism {code: 'CPE'})
WITH idx, r ORDER BY r.collectedAt LIMIT 1
WITH idx, r.collectedAt - duration({days: 7}) AS windowStart
MATCH (idx)-[:HAD_STAY]->(:Stay)-[o:OVERLAPS]-(:Stay)<-[:HAD_STAY]-(c:Patient)
WHERE o.overlapEnd >= windowStart
RETURN o.ward AS ward, count(DISTINCT c) AS exposedPatients
ORDER BY exposedPatients DESC, ward;

// Did anyone exposed through a two-step chain later test positive for the same organism?
// Returns paths, so run it in Neo4j Explore or the Query tool's graph view.
MATCH (idx:Patient)-[:HAS_RESULT]->(r:MicrobiologyResult:Positive)
      -[:TESTED_FOR]->(:Organism {code: 'CPE'})
WITH idx, r ORDER BY r.collectedAt LIMIT 1
MATCH p = (idx)-[:HAD_STAY]->(:Stay)-[o1:OVERLAPS]-(s1:Stay)
          -[:NEXT_STAY*0..3]->(:Stay)-[o2:OVERLAPS]-(:Stay)<-[:HAD_STAY]-(c:Patient)
          -[:HAS_RESULT]->(:MicrobiologyResult:Positive)-[:TESTED_FOR]->(:Organism {code: 'CPE'})
WHERE o2.overlapEnd >= o1.overlapStart
  AND c <> idx
RETURN p;
