/* Generated from config/balance/equipment-grades.json. */
(()=>{
const names=["D","D","C","B","A","S","SS","SSS"],colors=["#A7B9A3","#A7B9A3","#69B67B","#54B6B1","#6B9DDF","#9880D9","#C18ADB","#E8BA4E"],fish=[1,2,3,4,5,6,6,6];
window.game1EquipmentGrade=level=>{const band=Math.max(0,Math.min(names.length-1,Math.floor(level/10)));return {name:names[band]+(band>=5&&level%10>=5?'+':''),required:Math.max(1,band*10),color:colors[band],maxFishTier:fish[band]}};
})();
