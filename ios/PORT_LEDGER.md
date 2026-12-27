# Sky Bounty native port — function ledger

Source: `sky-bounty-publish/index.html` v2.9 game script (Three.js excluded).
Rule: 1:1 mapping, same name/inputs/outputs/constants, no silent merges.
Status: `stage1` = ported in Stage 1 checkpoint, `golden` = golden-tested,
`pending` = later stage. Regenerate: `python3 tools/make_ledger.py`.

## Data tables (45) -> Swift Codable structs / bundled JSON

- `AC` -> `DataTables.AC` — pending (stage 3, values golden-checked stage 1)
- `AIV1` -> `DataTables.AIV1` — pending (stage 3, values golden-checked stage 1)
- `APP_VERSION` -> `DataTables.APP_VERSION` — pending (stage 3, values golden-checked stage 1)
- `AXIS_X` -> `DataTables.AXIS_X` — pending (stage 3, values golden-checked stage 1)
- `BIOMES` -> `DataTables.BIOMES` — pending (stage 3, values golden-checked stage 1)
- `BOUND_R` -> `DataTables.BOUND_R` — pending (stage 3, values golden-checked stage 1)
- `BOUNTIES` -> `DataTables.BOUNTIES` — pending (stage 3, values golden-checked stage 1)
- `CHAPTER6` -> `DataTables.CHAPTER6` — pending (stage 3, values golden-checked stage 1)
- `CHAPTERS` -> `DataTables.CHAPTERS` — pending (stage 3, values golden-checked stage 1)
- `CHORDS` -> `DataTables.CHORDS` — pending (stage 3, values golden-checked stage 1)
- `CHUNK` -> `DataTables.CHUNK` — pending (stage 3, values golden-checked stage 1)
- `CITY` -> `DataTables.CITY` — pending (stage 3, values golden-checked stage 1)
- `CRATER_CELL` -> `DataTables.CRATER_CELL` — pending (stage 3, values golden-checked stage 1)
- `CRATER_TIERS` -> `DataTables.CRATER_TIERS` — pending (stage 3, values golden-checked stage 1)
- `DEVICE_TIERS` -> `DataTables.DEVICE_TIERS` — pending (stage 3, values golden-checked stage 1)
- `DIFF_LABELS` -> `DataTables.DIFF_LABELS` — pending (stage 3, values golden-checked stage 1)
- `DIFF_PRESETS` -> `DataTables.DIFF_PRESETS` — pending (stage 3, values golden-checked stage 1)
- `ECONOMY` -> `DataTables.ECONOMY` — pending (stage 3, values golden-checked stage 1)
- `FINALE_ACES` -> `DataTables.FINALE_ACES` — pending (stage 3, values golden-checked stage 1)
- `HAPTIC_PATTERNS` -> `DataTables.HAPTIC_PATTERNS` — pending (stage 3, values golden-checked stage 1)
- `JETS` -> `DataTables.JETS` — pending (stage 3, values golden-checked stage 1)
- `MISSIONS` -> `DataTables.MISSIONS` — pending (stage 3, values golden-checked stage 1)
- `MISSION_NAMES` -> `DataTables.MISSION_NAMES` — pending (stage 3, values golden-checked stage 1)
- `MISSION_TYPES` -> `DataTables.MISSION_TYPES` — pending (stage 3, values golden-checked stage 1)
- `NATIVE_HAPTIC_PATTERN` -> `DataTables.NATIVE_HAPTIC_PATTERN` — pending (stage 3, values golden-checked stage 1)
- `NATIVE_PAD_INDEX` -> `DataTables.NATIVE_PAD_INDEX` — pending (stage 3, values golden-checked stage 1)
- `PAD_GLYPHS` -> `DataTables.PAD_GLYPHS` — pending (stage 3, values golden-checked stage 1)
- `PROFILE_BUTTONS` -> `DataTables.PROFILE_BUTTONS` — pending (stage 3, values golden-checked stage 1)
- `RANKS` -> `DataTables.RANKS` — pending (stage 3, values golden-checked stage 1)
- `REGIONS` -> `DataTables.REGIONS` — pending (stage 3, values golden-checked stage 1)
- `REGION_COLS` -> `DataTables.REGION_COLS` — pending (stage 3, values golden-checked stage 1)
- `REGION_ORDER` -> `DataTables.REGION_ORDER` — pending (stage 3, values golden-checked stage 1)
- `REGION_W` -> `DataTables.REGION_W` — pending (stage 3, values golden-checked stage 1)
- `RUBBLE_COUNTS` -> `DataTables.RUBBLE_COUNTS` — pending (stage 3, values golden-checked stage 1)
- `S` -> `DataTables.S` — pending (stage 3, values golden-checked stage 1)
- `SCREENS` -> `DataTables.SCREENS` — pending (stage 3, values golden-checked stage 1)
- `SET` -> `DataTables.SET` — pending (stage 3, values golden-checked stage 1)
- `SKINS` -> `DataTables.SKINS` — pending (stage 3, values golden-checked stage 1)
- `TIMES` -> `DataTables.TIMES` — pending (stage 3, values golden-checked stage 1)
- `TIMES_OF_DAY` -> `DataTables.TIMES_OF_DAY` — pending (stage 3, values golden-checked stage 1)
- `UPGRADES` -> `DataTables.UPGRADES` — pending (stage 3, values golden-checked stage 1)
- `V1` -> `DataTables.V1` — pending (stage 3, values golden-checked stage 1)
- `V4` -> `DataTables.V4` — pending (stage 3, values golden-checked stage 1)
- `WIND` -> `DataTables.WIND` — pending (stage 3, values golden-checked stage 1)
- `WORLD` -> `DataTables.WORLD` — pending (stage 3, values golden-checked stage 1)

## Functions: 413 total, 27 stage-1 ported, 386 pending

### data (26)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `rankFor(xp)` | 121 | `Core.rankFor` | stage1 |
| `totalStars()` | 122 | `Core.totalStars` | pending |
| `standardBountiesClaimed()` | 170 | `Core.standardBountiesClaimed` | pending |
| `bountyUnlocked(b)` | 173 | `Core.bountyUnlocked` | pending |
| `bountyThreat(b)` | 176 | `Core.bountyThreat` | pending |
| `bountyById(id)` | 267 | `Core.bountyById` | pending |
| `missionById(id)` | 271 | `Core.missionById` | pending |
| `isNativeShell()` | 289 | `Core.isNativeShell` | pending |
| `sanitizeSettings()` | 296 | `Core.sanitizeSettings` | pending |
| `num(v,def,lo,hi)` | 297 | `Core.num` | pending |
| `aiT()` | 341 | `Core.aiT` | stage1 |
| `diff()` | 343 | `Core.diff` | stage1+golden |
| `freeCap()` | 354 | `Core.freeCap` | stage1+golden |
| `lerp(a,b,t)` | 360 | `Core.lerp` | stage1 |
| `rzT(key)` | 363 | `Core.rzT` | stage1 |
| `assistT()` | 365 | `Core.assistT` | stage1 |
| `realism()` | 368 | `Core.realism` | stage1+golden |
| `losBlocked(a,b)` | 391 | `Core.losBlocked` | stage1 |
| `persistSettings()` | 397 | `Core.persistSettings` | pending |
| `setDifficulty(name)` | 398 | `Core.setDifficulty` | pending |
| `setAiScale(v)` | 402 | `Core.setAiScale` | pending |
| `freshState()` | 408 | `Core.freshState` | pending |
| `jetDef()` | 415 | `Core.jetDef` | stage1 |
| `upgLevel(u,key)` | 416 | `Core.upgLevel` | stage1 |
| `stats()` | 420 | `Core.stats` | stage1+golden |
| `fmt$(n)` | 437 | `Core.fmt$` | pending |

### audio (8)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `playChord()` | 443 | `Core.playChord` | pending |
| `updateMusic()` | 459 | `Core.updateMusic` | pending |
| `audioInit()` | 465 | `Core.audioInit` | pending |
| `noiseBuf(dur)` | 492 | `Core.noiseBuf` | pending |
| `sfxThrottled(kind,minGap)` | 500 | `Core.sfxThrottled` | pending |
| `sfx(kind,vol)` | 505 | `Core.sfx` | pending |
| `env(g,a,peak,dur)` | 510 | `Core.env` | pending |
| `engineSound(speedRatio,boosting,active)` | 562 | `Core.engineSound` | pending |

### three setup (114)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `rand(seed)` | 580 | `Core.rand` | stage1+golden |
| `smoothstep(a,b,x)` | 582 | `Core.smoothstep` | stage1 |
| `vnoise(x,z)` | 583 | `Core.vnoise` | stage1+golden |
| `rebuildBuildingGrid()` | 609 | `Core.rebuildBuildingGrid` | pending |
| `biome()` | 618 | `Core.biome` | stage1 |
| `of(x,z,seed)` | 626 | `Core.of` | pending |
| `homeRegion()` | 653 | `Core.homeRegion` | stage1 |
| `regionWeights(x,z)` | 657 | `Core.regionWeights` | stage1+golden |
| `regionAt(x,z)` | 681 | `Core.regionAt` | stage1+golden |
| `regionColors()` | 687 | `Core.regionColors` | pending |
| `baseHeightAt(x,z)` | 700 | `Core.baseHeightAt` | stage1+golden |
| `craterCells(c)` | 785 | `Core.craterCells` | stage1 |
| `hashCrater(c)` | 792 | `Core.hashCrater` | pending |
| `unhashCrater(c)` | 796 | `Core.unhashCrater` | pending |
| `cratersNear(x,z)` | 802 | `Core.cratersNear` | stage1 |
| `deformAt(x,z)` | 805 | `Core.deformAt` | stage1+golden |
| `scorchAt(x,z)` | 819 | `Core.scorchAt` | stage1 |
| `heightAt(x,z)` | 827 | `Core.heightAt` | stage1+golden |
| `craterMaterial()` | 840 | `Core.craterMaterial` | pending |
| `removeCraterOverlay(crater)` | 847 | `Core.removeCraterOverlay` | pending |
| `buildCraterOverlay(crater)` | 853 | `Core.buildCraterOverlay` | pending |
| `pushVertex(t,ang)` | 861 | `Core.pushVertex` | pending |
| `vid(ring,si)` | 887 | `Core.vid` | pending |
| `refreshCraterOverlaysAround(crater)` | 917 | `Core.refreshCraterOverlaysAround` | pending |
| `groundImpactFx(x,z,tier,scale)` | 929 | `Core.groundImpactFx` | pending |
| `addCrater(x,z,tier,scale)` | 946 | `Core.addCrater` | pending |
| `applyCrater(job)` | 956 | `Core.applyCrater` | pending |
| `processDeformQueues(budgetMs)` | 1015 | `Core.processDeformQueues` | pending |
| `ensureRubblePool()` | 1033 | `Core.ensureRubblePool` | pending |
| `spawnRubble(crater,erupt)` | 1056 | `Core.spawnRubble` | pending |
| `freeRubbleFor(crater)` | 1104 | `Core.freeRubbleFor` | pending |
| `clearRubble()` | 1116 | `Core.clearRubble` | pending |
| `updateRubble(dt)` | 1126 | `Core.updateRubble` | pending |
| `rubbleStats()` | 1157 | `Core.rubbleStats` | pending |
| `makeCraterFire(crater)` | 1167 | `Core.makeCraterFire` | pending |
| `maybeStartCraterFire(crater)` | 1204 | `Core.maybeStartCraterFire` | pending |
| `clearCraterFires()` | 1210 | `Core.clearCraterFires` | pending |
| `updateCraterFires(dt)` | 1215 | `Core.updateCraterFires` | pending |
| `craterFireStats()` | 1255 | `Core.craterFireStats` | pending |
| `blastTree(t,kind,bx,bz,power)` | 1264 | `Core.blastTree` | pending |
| `blastTreesAt(bx,bz,r,power,maxBlast)` | 1297 | `Core.blastTreesAt` | pending |
| `updateDynamicTrees(dt)` | 1335 | `Core.updateDynamicTrees` | pending |
| `clearDynamicTrees()` | 1378 | `Core.clearDynamicTrees` | pending |
| `dynamicTreeStats()` | 1383 | `Core.dynamicTreeStats` | pending |
| `snapshotSessionTerrain()` | 1394 | `Core.snapshotSessionTerrain` | pending |
| `clearSessionTerrain()` | 1402 | `Core.clearSessionTerrain` | pending |
| `resetTerrain(silent)` | 1406 | `Core.resetTerrain` | pending |
| `texCanvas(w,h)` | 1425 | `Core.texCanvas` | pending |
| `makeWindowTexture()` | 1436 | `Core.makeWindowTexture` | pending |
| `makeDetailTexture()` | 1471 | `Core.makeDetailTexture` | pending |
| `makeBarkTexture()` | 1512 | `Core.makeBarkTexture` | pending |
| `makePanelTexture()` | 1536 | `Core.makePanelTexture` | pending |
| `makeRunwayTexture()` | 1570 | `Core.makeRunwayTexture` | pending |
| `softCircleTexture()` | 1604 | `Core.softCircleTexture` | pending |
| `coloredGeo(geo,hex)` | 1612 | `Core.coloredGeo` | pending |
| `jitterGeo(geo,amt,seed)` | 1620 | `Core.jitterGeo` | pending |
| `branchGeo(x,y,z,len,rad,tilt,rotY,hex)` | 1633 | `Core.branchGeo` | pending |
| `treeGeometry(kind)` | 1639 | `Core.treeGeometry` | pending |
| `rockGeometry()` | 1713 | `Core.rockGeometry` | pending |
| `mesaGeometry()` | 1717 | `Core.mesaGeometry` | pending |
| `windify(mat)` | 1729 | `Core.windify` | pending |
| `sunDirection()` | 1751 | `Core.sunDirection` | pending |
| `applyTimeOfDay()` | 1756 | `Core.applyTimeOfDay` | pending |
| `sunWater(mat)` | 1776 | `Core.sunWater` | pending |
| `buildWorld()` | 1787 | `Core.buildWorld` | pending |
| `viewportSize()` | 1867 | `Core.viewportSize` | pending |
| `autoUiScale(w,h)` | 1876 | `Core.autoUiScale` | pending |
| `applyUiScale()` | 1881 | `Core.applyUiScale` | pending |
| `resizeRenderer()` | 1893 | `Core.resizeRenderer` | pending |
| `initContextLossRecovery(canvas)` | 1903 | `Core.initContextLossRecovery` | pending |
| `nearR()` | 1952 | `Core.nearR` | pending |
| `midR()` | 1953 | `Core.midR` | pending |
| `nearSeg()` | 1954 | `Core.nearSeg` | pending |
| `midSeg()` | 1955 | `Core.midSeg` | pending |
| `chunkCacheStats()` | 1956 | `Core.chunkCacheStats` | pending |
| `terrainColorAt(x,z,h,slope,b,tmpC,cGrass,cDry,cRock,cSnow,cSand,cDeep)` | 1961 | `Core.terrainColorAt` | pending |
| `biomeColors(b)` | 1992 | `Core.biomeColors` | pending |
| `fixTerrainUV(geo,ox,oz)` | 1998 | `Core.fixTerrainUV` | pending |
| `buildFarTerrain()` | 2005 | `Core.buildFarTerrain` | pending |
| `chunkKey(cx,cz)` | 2037 | `Core.chunkKey` | pending |
| `buildChunkSlice(chunk,budgetMs)` | 2041 | `Core.buildChunkSlice` | pending |
| `colorChunkRow(chunk,row,b,cols,colors,step)` | 2077 | `Core.colorChunkRow` | pending |
| `startChunkBuild(cx,cz,seg,isNear,instant)` | 2094 | `Core.startChunkBuild` | pending |
| `setChunkVisible(chunk,vis)` | 2135 | `Core.setChunkVisible` | pending |
| `disposeChunk(chunk)` | 2139 | `Core.disposeChunk` | pending |
| `cacheChunk(chunk)` | 2150 | `Core.cacheChunk` | pending |
| `streamTerrain(instant,focusX,focusZ)` | 2164 | `Core.streamTerrain` | pending |
| `updateChunkVisibility(fx,fz)` | 2201 | `Core.updateChunkVisibility` | pending |
| `updateStreaming(dt)` | 2224 | `Core.updateStreaming` | pending |
| `startScatter(chunk,instant)` | 2234 | `Core.startScatter` | pending |
| `stepScatter(chunk,budgetMs)` | 2255 | `Core.stepScatter` | pending |
| `finalizeScatter(chunk,st)` | 2309 | `Core.finalizeScatter` | pending |
| `scatterChunkProps(chunk)` | 2407 | `Core.scatterChunkProps` | pending |
| `refreshFarTerrainAround(x,z,r)` | 2408 | `Core.refreshFarTerrainAround` | pending |
| `refreshTerrainAround(x,z,r)` | 2444 | `Core.refreshTerrainAround` | pending |
| `refreshChunkWindow(chunk,x,z,r)` | 2458 | `Core.refreshChunkWindow` | pending |
| `destroyPropsInRadius(crater)` | 2503 | `Core.destroyPropsInRadius` | pending |
| `restoreBuildingMesh(mesh)` | 2560 | `Core.restoreBuildingMesh` | pending |
| `queueWaterCheck(crater)` | 2582 | `Core.queueWaterCheck` | pending |
| `splashAt(pos,big)` | 2600 | `Core.splashAt` | pending |
| `startWaterSearch(crater)` | 2609 | `Core.startWaterSearch` | pending |
| `stepWaterSearch(budgetCells)` | 2617 | `Core.stepWaterSearch` | pending |
| `finishWaterSearch(connected)` | 2640 | `Core.finishWaterSearch` | pending |
| `removeCraterWater(crater)` | 2684 | `Core.removeCraterWater` | pending |
| `updateWaterFills(dt)` | 2693 | `Core.updateWaterFills` | pending |
| `buildingGeometry()` | 2732 | `Core.buildingGeometry` | pending |
| `roofPart(geo,x,y,z)` | 2739 | `Core.roofPart` | pending |
| `waterPatchMaterial()` | 2763 | `Core.waterPatchMaterial` | pending |
| `refreshPatchTerrain(patch)` | 2780 | `Core.refreshPatchTerrain` | pending |
| `activateWaterPatch(x,z)` | 2803 | `Core.activateWaterPatch` | pending |
| `disturbWater(x,z,amp,radius)` | 2845 | `Core.disturbWater` | pending |
| `clearWaterPatches()` | 2860 | `Core.clearWaterPatches` | pending |
| `updateWaterSim(dt)` | 2867 | `Core.updateWaterSim` | pending |
| `waterSimStats()` | 2927 | `Core.waterSimStats` | pending |

### v2.8 region FX + ambient animation (14)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `updateRegionFx(dt)` | 2941 | `Core.updateRegionFx` | pending |
| `footprintGround(x,z,hw,hd,rot)` | 2991 | `Core.footprintGround` | pending |
| `makeTown(cx0,cz0,cr,count,hMin,hMax,keyPrefix,seedOff)` | 3003 | `Core.makeTown` | pending |
| `rebuildWorld(cfg,focusX,focusZ,preserve)` | 3069 | `Core.rebuildWorld` | pending |
| `detectDeviceTier()` | 3397 | `Core.detectDeviceTier` | pending |
| `deviceTier()` | 3431 | `Core.deviceTier` | pending |
| `setDeviceTier(t)` | 3441 | `Core.setDeviceTier` | pending |
| `tierParams()` | 3449 | `Core.tierParams` | pending |
| `noteRafInterval(rawDt)` | 3450 | `Core.noteRafInterval` | pending |
| `targetFps()` | 3470 | `Core.targetFps` | pending |
| `qualityTier()` | 3478 | `Core.qualityTier` | pending |
| `applyQuality()` | 3501 | `Core.applyQuality` | pending |
| `dynResStep(scale,frameMs,targetFps)` | 3549 | `Core.dynResStep` | pending |
| `adaptiveQuality(dt,rawDt)` | 3556 | `Core.adaptiveQuality` | pending |

### jet models (11)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `stdMat(color,rough,metal,emissive,ei)` | 3588 | `Core.stdMat` | pending |
| `basicMat(color,opacity)` | 3595 | `Core.basicMat` | pending |
| `sharedGeo(key,make)` | 3603 | `Core.sharedGeo` | pending |
| `wingMesh(span,chord,sweep,thick,mat)` | 3607 | `Core.wingMesh` | pending |
| `mergeStaticParts(grp,keepRoots)` | 3629 | `Core.mergeStaticParts` | pending |
| `buildJet(def,bodyColor,accentColor)` | 3690 | `Core.buildJet` | pending |
| `fin(x,cant)` | 3741 | `Core.fin` | pending |
| `aileron(side)` | 3837 | `Core.aileron` | pending |
| `animateSurfaces(mesh,pitch,roll,dt)` | 3883 | `Core.animateSurfaces` | pending |
| `buildDrone(color)` | 3896 | `Core.buildDrone` | pending |
| `buildGroundTarget(kind)` | 3957 | `Core.buildGroundTarget` | pending |

### pools (15)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `makeParticleMaterial(color,additive)` | 4061 | `Core.makeParticleMaterial` | pending |
| `updatePointScale()` | 4083 | `Core.updatePointScale` | pending |
| `initPools()` | 4093 | `Core.initPools` | pending |
| `spawnRepairPickup(pos,amount)` | 4190 | `Core.spawnRepairPickup` | pending |
| `updatePickups(dt)` | 4201 | `Core.updatePickups` | pending |
| `spawnParticles(pos,color,count,speed,life,size,grav,mode)` | 4219 | `Core.spawnParticles` | pending |
| `spawnRipple(pos,big)` | 4253 | `Core.spawnRipple` | pending |
| `updateParticlePool(pool,dt)` | 4262 | `Core.updateParticlePool` | pending |
| `explode(pos,big)` | 4280 | `Core.explode` | pending |
| `updatePools(dt)` | 4303 | `Core.updatePools` | pending |
| `syncBulletInstances()` | 4334 | `Core.syncBulletInstances` | pending |
| `fireBullet(pool,from,dir,speed,dmg,life)` | 4352 | `Core.fireBullet` | pending |
| `spawnWreck(entity,tier)` | 4365 | `Core.spawnWreck` | pending |
| `spawnSmokeColumn(pos,life)` | 4379 | `Core.spawnSmokeColumn` | pending |
| `updateWrecks(dt)` | 4383 | `Core.updateWrecks` | pending |

### game state (15)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `rumble(strong,weak,ms)` | 4434 | `Core.rumble` | pending |
| `nativeHaptic(pattern,intensity,durationMs)` | 4468 | `Core.nativeHaptic` | pending |
| `haptic(kind)` | 4477 | `Core.haptic` | pending |
| `deployFlares()` | 4491 | `Core.deployFlares` | pending |
| `restorePlayerModel()` | 4524 | `Core.restorePlayerModel` | pending |
| `makePlayer()` | 4559 | `Core.makePlayer` | pending |
| `resetPlayerAt(x,y,z,heading)` | 4576 | `Core.resetPlayerAt` | pending |
| `syncPlayerMesh(dt)` | 4607 | `Core.syncPlayerMesh` | pending |
| `clearEntities()` | 4628 | `Core.clearEntities` | pending |
| `spawnDrone(x,y,z,opts)` | 4643 | `Core.spawnDrone` | pending |
| `spawnAce(bounty,x,y,z,opts)` | 4659 | `Core.spawnAce` | pending |
| `spawnBountyHunt(b,x,y,z)` | 4678 | `Core.spawnBountyHunt` | pending |
| `bountyConditionMet(b)` | 4691 | `Core.bountyConditionMet` | pending |
| `spawnGround(kind,x,z,opts)` | 4703 | `Core.spawnGround` | pending |
| `spawnRing(x,y,z,heading)` | 4724 | `Core.spawnRing` | pending |

### missions (19)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `safeAlt(x,z,above)` | 4734 | `Core.safeAlt` | pending |
| `showLoading(title,sub,work)` | 4735 | `Core.showLoading` | pending |
| `scatterPoint(seed,i,rMin,rMax)` | 4758 | `Core.scatterPoint` | pending |
| `spawnTransport()` | 4763 | `Core.spawnTransport` | pending |
| `startMission(id)` | 4775 | `Core.startMission` | pending |
| `setupMission(def)` | 4782 | `Core.setupMission` | pending |
| `drones(n,hp,speed,opts)` | 4796 | `Core.drones` | pending |
| `grounds(n)` | 4806 | `Core.grounds` | pending |
| `gates(n,above,timer)` | 4816 | `Core.gates` | pending |
| `findShoreline()` | 4934 | `Core.findShoreline` | pending |
| `spawnDefenseWave()` | 4948 | `Core.spawnDefenseWave` | pending |
| `startFreeFlight()` | 4960 | `Core.startFreeFlight` | pending |
| `dailyDef()` | 5011 | `Core.dailyDef` | pending |
| `startDaily()` | 5027 | `Core.startDaily` | pending |
| `spawnEndlessWave()` | 5032 | `Core.spawnEndlessWave` | pending |
| `startEndless()` | 5051 | `Core.startEndless` | pending |
| `enterFlight()` | 5067 | `Core.enterFlight` | pending |
| `endMission(win,reason)` | 5081 | `Core.endMission` | pending |
| `quitToMenu()` | 5155 | `Core.quitToMenu` | pending |

### combat (23)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `earnCash(n,label)` | 5169 | `Core.earnCash` | pending |
| `earnXP(n)` | 5175 | `Core.earnXP` | pending |
| `damagePlayer(dmg,sourcePos)` | 5187 | `Core.damagePlayer` | pending |
| `killEnemy(e)` | 5212 | `Core.killEnemy` | pending |
| `killGround(g)` | 5245 | `Core.killGround` | pending |
| `showHitFeedback(dmg,hitPos,kill)` | 5261 | `Core.showHitFeedback` | pending |
| `damageTarget(t,dmg,hitPos,fromPlayer)` | 5283 | `Core.damageTarget` | pending |
| `checkMissionProgress()` | 5292 | `Core.checkMissionProgress` | pending |
| `updateObjectiveSub()` | 5326 | `Core.updateObjectiveSub` | pending |
| `showObjective()` | 5351 | `Core.showObjective` | pending |
| `setObjective(main,sub)` | 5356 | `Core.setObjective` | pending |
| `toast(msg)` | 5362 | `Core.toast` | pending |
| `launchMissile(from,target,friendly,dmg)` | 5368 | `Core.launchMissile` | pending |
| `segmentGroundHit(a,b)` | 5380 | `Core.segmentGroundHit` | pending |
| `updateMissiles(dt)` | 5401 | `Core.updateMissiles` | pending |
| `leadPoint(t,out)` | 5465 | `Core.leadPoint` | pending |
| `updateGunHeat(dt,st)` | 5484 | `Core.updateGunHeat` | pending |
| `playerFire(dt)` | 5508 | `Core.playerFire` | pending |
| `tryFireMissile()` | 5557 | `Core.tryFireMissile` | pending |
| `updateLock(dt)` | 5573 | `Core.updateLock` | pending |
| `consider(t)` | 5604 | `Core.consider` | pending |
| `segHitDist2(a,b,c)` | 5641 | `Core.segHitDist2` | pending |
| `updateBullets(dt)` | 5649 | `Core.updateBullets` | pending |

### enemy AI (9)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `steerToward(e,targetPos,dt,turnRate)` | 5703 | `Core.steerToward` | pending |
| `burstCd(e,burstSize,pauseBase)` | 5725 | `Core.burstCd` | pending |
| `enemyShoot(e,targetPos,spread,dmg,speed)` | 5732 | `Core.enemyShoot` | pending |
| `enemyAI(e)` | 5757 | `Core.enemyAI` | pending |
| `coverPoint(e,out)` | 5762 | `Core.coverPoint` | pending |
| `updateEnemies(dt)` | 5773 | `Core.updateEnemies` | pending |
| `interceptSpawnPos(dist,spreadDeg)` | 5989 | `Core.interceptSpawnPos` | pending |
| `recycleEnemy(e,dist)` | 6001 | `Core.recycleEnemy` | pending |
| `spawnDirector(dt)` | 6011 | `Core.spawnDirector` | pending |

### player flight (4)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `smoothDamp(cur,target,vel,lambda,dt)` | 6040 | `Core.smoothDamp` | stage1 |
| `updatePlayer(dt)` | 6050 | `Core.updatePlayer` | stage1+golden |
| `strongest(a,b)` | 6077 | `Core.strongest` | pending |
| `updateMission(dt)` | 6268 | `Core.updateMission` | pending |

### HUD (21)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `$(id)` | 6450 | `Core.$` | pending |
| `updateTopBar()` | 6451 | `Core.updateTopBar` | pending |
| `setText(id,val)` | 6457 | `Core.setText` | pending |
| `setWidth(id,pct)` | 6462 | `Core.setWidth` | pending |
| `clearToast()` | 6468 | `Core.clearToast` | pending |
| `updateHUD(force)` | 6473 | `Core.updateHUD` | pending |
| `promptChips(incoming)` | 6544 | `Core.promptChips` | pending |
| `k(key,label)` | 6554 | `Core.k` | pending |
| `p(el,label)` | 6566 | `Core.p` | pending |
| `updatePromptContext(force,incoming)` | 6579 | `Core.updatePromptContext` | pending |
| `projectToScreen(pos)` | 6599 | `Core.projectToScreen` | pending |
| `objectiveTarget()` | 6605 | `Core.objectiveTarget` | pending |
| `hideMarker()` | 6627 | `Core.hideMarker` | pending |
| `hideLock()` | 6628 | `Core.hideLock` | pending |
| `placeEl(el,x,y)` | 6630 | `Core.placeEl` | pending |
| `updateEnemyLabels()` | 6636 | `Core.updateEnemyLabels` | pending |
| `clampHudPoint(x,y)` | 6676 | `Core.clampHudPoint` | pending |
| `clampLockPoint(x,y)` | 6686 | `Core.clampLockPoint` | pending |
| `updateMarkerAndLock()` | 6694 | `Core.updateMarkerAndLock` | pending |
| `drawRadar()` | 6797 | `Core.drawRadar` | pending |
| `plot(pos,color,size)` | 6807 | `Core.plot` | pending |

### camera (2)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `placeSun()` | 6826 | `Core.placeSun` | pending |
| `updateCamera(dt)` | 6832 | `Core.updateCamera` | pending |

### screens / UI (16)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `showScreen(id)` | 6915 | `Core.showScreen` | pending |
| `refreshMenu()` | 6950 | `Core.refreshMenu` | pending |
| `statBar(label,val,max)` | 6972 | `Core.statBar` | pending |
| `starHtml(id)` | 6977 | `Core.starHtml` | pending |
| `renderMissions()` | 6982 | `Core.renderMissions` | pending |
| `renderStats()` | 7015 | `Core.renderStats` | pending |
| `aiValText()` | 7062 | `Core.aiValText` | pending |
| `aiControlsHtml(withPeaceful)` | 7065 | `Core.aiControlsHtml` | pending |
| `syncAiControls()` | 7079 | `Core.syncAiControls` | pending |
| `renderAiControls()` | 7096 | `Core.renderAiControls` | pending |
| `segRow(id,name,desc,options,current)` | 7119 | `Core.segRow` | pending |
| `renderSettings()` | 7126 | `Core.renderSettings` | pending |
| `renderHangar()` | 7332 | `Core.renderHangar` | pending |
| `upgradeCost(u,level)` | 7363 | `Core.upgradeCost` | pending |
| `renderUpgrades()` | 7364 | `Core.renderUpgrades` | pending |
| `renderBounties()` | 7392 | `Core.renderBounties` | pending |

### input (87)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `isTouchDevice()` | 7429 | `Core.isTouchDevice` | pending |
| `defaultInput()` | 7441 | `Core.defaultInput` | pending |
| `noteInput(kind)` | 7442 | `Core.noteInput` | pending |
| `touchShouldShow()` | 7454 | `Core.touchShouldShow` | pending |
| `updateTouchVisibility()` | 7462 | `Core.updateTouchVisibility` | pending |
| `syncChrome()` | 7480 | `Core.syncChrome` | pending |
| `showPadChipBriefly()` | 7492 | `Core.showPadChipBriefly` | pending |
| `cycleCamera()` | 7497 | `Core.cycleCamera` | pending |
| `switchLockTarget()` | 7502 | `Core.switchLockTarget` | pending |
| `openObjectives()` | 7515 | `Core.openObjectives` | pending |
| `row(k,v)` | 7519 | `Core.row` | pending |
| `fastTravelToMarker()` | 7546 | `Core.fastTravelToMarker` | pending |
| `pauseGame()` | 7569 | `Core.pauseGame` | pending |
| `resumeGame()` | 7581 | `Core.resumeGame` | pending |
| `pollKeys()` | 7637 | `Core.pollKeys` | pending |
| `toggleMouseSteer()` | 7665 | `Core.toggleMouseSteer` | pending |
| `toggleMute()` | 7670 | `Core.toggleMute` | pending |
| `resetStickVisual()` | 7679 | `Core.resetStickVisual` | pending |
| `clearHeldInputs()` | 7687 | `Core.clearHeldInputs` | pending |
| `bindHold(id,on,off)` | 7718 | `Core.bindHold` | pending |
| `start(ev)` | 7720 | `Core.start` | pending |
| `end(ev)` | 7730 | `Core.end` | pending |
| `initTouch()` | 7743 | `Core.initTouch` | pending |
| `stickRadius()` | 7760 | `Core.stickRadius` | pending |
| `stickMove(ev)` | 7764 | `Core.stickMove` | pending |
| `stickStart(ev)` | 7773 | `Core.stickStart` | pending |
| `stickDrag(ev)` | 7789 | `Core.stickDrag` | pending |
| `stickEnd(ev)` | 7792 | `Core.stickEnd` | pending |
| `saveCode()` | 7812 | `Core.saveCode` | pending |
| `parseSaveCode(code)` | 7817 | `Core.parseSaveCode` | pending |
| `sanitizeSaveData(data)` | 7828 | `Core.sanitizeSaveData` | pending |
| `applySaveData(data,rebuild)` | 7867 | `Core.applySaveData` | pending |
| `loadCode(code)` | 7887 | `Core.loadCode` | pending |
| `storageGet()` | 7894 | `Core.storageGet` | pending |
| `autosaveStatusText()` | 7897 | `Core.autosaveStatusText` | pending |
| `updateSaveNote()` | 7905 | `Core.updateSaveNote` | pending |
| `autosaveNow()` | 7911 | `Core.autosaveNow` | pending |
| `autosaveSoon()` | 7921 | `Core.autosaveSoon` | pending |
| `clearAutosave()` | 7925 | `Core.clearAutosave` | pending |
| `loadAutosave()` | 7930 | `Core.loadAutosave` | pending |
| `requestWakeLock()` | 7947 | `Core.requestWakeLock` | pending |
| `releaseWakeLock()` | 7961 | `Core.releaseWakeLock` | pending |
| `setWakeLockWanted(wanted)` | 7970 | `Core.setWakeLockWanted` | pending |
| `versionNewer(a,b)` | 7979 | `Core.versionNewer` | pending |
| `checkForUpdate()` | 7987 | `Core.checkForUpdate` | pending |
| `menuButtons()` | 8015 | `Core.menuButtons` | pending |
| `focusKeyOf(el)` | 8025 | `Core.focusKeyOf` | pending |
| `focusSectionOf(el)` | 8040 | `Core.focusSectionOf` | pending |
| `refreshMenuFocus()` | 8051 | `Core.refreshMenuFocus` | pending |
| `setMenuFocus(idx)` | 8073 | `Core.setMenuFocus` | pending |
| `menuNav(dir)` | 8089 | `Core.menuNav` | pending |
| `menuMove(dx,dy)` | 8098 | `Core.menuMove` | pending |
| `menuAdjust(dir)` | 8144 | `Core.menuAdjust` | pending |
| `menuSectionNav(dir)` | 8163 | `Core.menuSectionNav` | pending |
| `menuConfirm()` | 8181 | `Core.menuConfirm` | pending |
| `menuBack()` | 8189 | `Core.menuBack` | pending |
| `menuButtonAction()` | 8198 | `Core.menuButtonAction` | pending |
| `padBrandOf(id)` | 8248 | `Core.padBrandOf` | pending |
| `brandDisplayName(profile)` | 8258 | `Core.brandDisplayName` | pending |
| `glyphLabel(el,brand)` | 8263 | `Core.glyphLabel` | pending |
| `glyphChip(el,brand)` | 8274 | `Core.glyphChip` | pending |
| `promptHtml(el,label)` | 8286 | `Core.promptHtml` | pending |
| `escapeHtml(s)` | 8289 | `Core.escapeHtml` | pending |
| `padShortName(id)` | 8293 | `Core.padShortName` | pending |
| `padStickValues(x,y)` | 8298 | `Core.padStickValues` | pending |
| `padStick(pad,i,j)` | 8310 | `Core.padStick` | pending |
| `padButtonState(pad,i,threshold)` | 8313 | `Core.padButtonState` | pending |
| `padTriggerState(pad,i)` | 8320 | `Core.padTriggerState` | pending |
| `padThumbstickState(pad,i,j)` | 8328 | `Core.padThumbstickState` | pending |
| `extendedGamepadProfile(pad,idx)` | 8339 | `Core.extendedGamepadProfile` | pending |
| `profileActivity(profile,prev)` | 8368 | `Core.profileActivity` | pending |
| `showPadToast(html,warn)` | 8393 | `Core.showPadToast` | pending |
| `setPadActive(active,name)` | 8408 | `Core.setPadActive` | pending |
| `renderPadPrompts()` | 8449 | `Core.renderPadPrompts` | pending |
| `bindRow(el,action,appleName,missingNote)` | 8467 | `Core.bindRow` | pending |
| `renderControls()` | 8474 | `Core.renderControls` | pending |
| `missing(el,alternate)` | 8484 | `Core.missing` | pending |
| `nativePadSnapshot()` | 8552 | `Core.nativePadSnapshot` | pending |
| `pollGamepad(dt)` | 8582 | `Core.pollGamepad` | pending |
| `held(el)` | 8672 | `Core.held` | pending |
| `edge(el)` | 8673 | `Core.edge` | pending |
| `dpadEdge(dir)` | 8676 | `Core.dpadEdge` | pending |
| `stickDir(st)` | 8733 | `Core.stickDir` | pending |
| `testElRow(el,state,note)` | 8774 | `Core.testElRow` | pending |
| `stickPlot(label,st,btnState)` | 8783 | `Core.stickPlot` | pending |
| `padTestHtml()` | 8790 | `Core.padTestHtml` | pending |
| `updatePadTestPanels()` | 8851 | `Core.updatePadTestPanels` | pending |

### rotate / fullscreen / standalone (14)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `isPortrait()` | 8868 | `Core.isPortrait` | pending |
| `checkRotate()` | 8869 | `Core.checkRotate` | pending |
| `isStandalone()` | 8887 | `Core.isStandalone` | pending |
| `canFullscreen()` | 8895 | `Core.canFullscreen` | pending |
| `isFullscreen()` | 8899 | `Core.isFullscreen` | pending |
| `fullscreenLabel()` | 8902 | `Core.fullscreenLabel` | pending |
| `fullscreenDescText()` | 8909 | `Core.fullscreenDescText` | pending |
| `updateFullscreenUI()` | 8921 | `Core.updateFullscreenUI` | pending |
| `applyNativeShellUI()` | 8943 | `Core.applyNativeShellUI` | pending |
| `showFullscreenInstructions()` | 8969 | `Core.showFullscreenInstructions` | pending |
| `tryOrientationLock()` | 8974 | `Core.tryOrientationLock` | pending |
| `toggleFullscreen()` | 8982 | `Core.toggleFullscreen` | pending |
| `initPlatform()` | 9007 | `Core.initPlatform` | pending |
| `onFsChange()` | 9017 | `Core.onFsChange` | pending |

### wiring (2)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `wireUI()` | 9038 | `Core.wireUI` | pending |
| `done(ok)` | 9107 | `Core.done` | pending |

### main loop (13)

| JS function | line | Swift counterpart | status |
|---|---|---|---|
| `perfStats()` | 9141 | `Core.perfStats` | pending |
| `pct(p)` | 9143 | `Core.pct` | pending |
| `queueFrameJob(fn)` | 9163 | `Core.queueFrameJob` | pending |
| `runFrameJobs(budgetMs,nowFn)` | 9164 | `Core.runFrameJobs` | pending |
| `updateFpsOverlayVisibility()` | 9175 | `Core.updateFpsOverlayVisibility` | pending |
| `updateFpsOverlay(rawDt)` | 9179 | `Core.updateFpsOverlay` | pending |
| `perfLowFps()` | 9216 | `Core.perfLowFps` | pending |
| `checkPerfGovernor(force)` | 9222 | `Core.checkPerfGovernor` | pending |
| `openPerfMenu(low,native)` | 9234 | `Core.openPerfMenu` | pending |
| `applyAutoTune()` | 9263 | `Core.applyAutoTune` | pending |
| `dismissPerfMenu()` | 9285 | `Core.dismissPerfMenu` | pending |
| `frame(now)` | 9291 | `Core.frame` | pending |
| `init()` | 9418 | `Core.init` | pending |

## v3.1 full port status (2026-12-27)

The generated per-function list above predates the full port. System-level
status of the v3.1 native build (honest: "ported" = same constants/logic
from web v2.9.1; "approx" = same behaviour, implementation differs):

- Data tables (jets/upgrades/skins/ranks/bounties/chapters/65 missions/
  economy): ported, node deep-compared exact vs JS. GOLDEN.
- RNG/noise/terrain/regions/craters/difficulty/realism/stats/economy
  math: ported Stage 1 + crater tiers. GOLDEN (goldens.json).
- Flight model: ported constants (authority, stall, smoothDamp lambdas,
  boost/brake, ceiling/bounds). Trace golden: pending.
- Combat (cannon/missiles/flares/lock/focus/lead/heat): ported stats and
  rates; aim-assist weight formula ported. Weapon trace golden: pending.
- Enemy AI state machine (patrol/intercept/attack/flee/evade/regroup/
  retreat/objective, elite floor 0.82, director): ported structure and
  thresholds; steering integration approx (turn-rate lerp vs JS quaternion
  slerp). AI trace golden: pending.
- Missions (all 14 types + daily/endless/free), rewards/stars/NG+:
  ported. Economy table GOLDEN.
- Save schema v2 + codes + sanitize/repair: ported, byte-identical code
  format verified vs web btoa path.
- Input GCController/touch/keyboard, menu nav, no camera lock-on: ported.
- Audio AVAudioEngine synth + haptics: approx (same events/patterns,
  synthesized natively; not sample-identical to WebAudio graph).
- Governor 70% 1%-low + auto-tune + FPS diagnostic: ported rule.
- World gen (towns/villages/tower/vegetation scatter): approx — same
  formulas/densities, scatter grid simplified vs JS chunk streaming.
- Water: fresnel shader + bounded wave patches + crater flood capped at
  source level: ported behaviour; patch grid coarser than JS.
- Destructible terrain tiers/rubble/fire/tree blasts: ported tiers/counts.

### Visual parity per system (look like the same thing)
- Palette sky/sun/fog/terrain/biomes/water/HUD: exact JS hex values.
- Lighting: sun direction/intensity + hemisphere + rim + ACES-equivalent
  tone mapping + horizon haze + cirrus: ported to Metal shaders.
- Shadows: 2048 PCF shadow map following player (web: PCF too) + blob
  shadows under flyers. Shadow radius smaller than web.
- Models: jet builder ported (lathe fuselage, canopy, spine stripe,
  swept/delta wings, wingtip pods/nav lights, canards, twin fins,
  tailplanes, intakes, engines, pitot, underwing missiles); drone,
  turret/SAM/depot, pine/tree/cactus/snag/rock/mesa, tower, ring:
  procedural equivalents, silhouette-matched, not vertex-identical.
- Procedural textures: building windows in fragment shader; panel lines/
  bark/terrain detail/runway markings NOT yet ported (vertex color +
  terrain color function instead). Known gap.
- Effects: tracers, normal-blend smoke, explosions, contrails,
  afterburner, crater rubble/fire, splash/ripples, soft clouds:
  ported look, billboard particles with screen-size caps.
- HUD/menus: SwiftUI mirror of web CSS layout/palette/typography.
- Screenshot proof: JS-vs-Swift same-seed captures require the device
  (no iOS simulator in sandbox; CI builds unsigned device IPA only).
  Closest evidence: goldens/terrain-js-vs-port.png (Stage 1 terrain).
  Device comparison scenes for the user: spawn (forest golden), desert
  mission, swamp region, Meridian City, combat lock-on, main menu.
