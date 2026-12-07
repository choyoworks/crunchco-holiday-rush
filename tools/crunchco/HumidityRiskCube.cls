Class CrunchCo.HumidityRiskCube Extends %DeepSee.CubeDefinition
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="CrunchCoHumidityRiskCube" sourceClass="CrunchCo.HumidityForecast">
  <dimension name="Warehouse" type="data">
    <hierarchy name="H1">
      <level name="Id" sourceProperty="WarehouseId" />
    </hierarchy>
  </dimension>
  <dimension name="Source" type="data">
    <hierarchy name="H1">
      <level name="Name" sourceProperty="WeatherSource" />
    </hierarchy>
  </dimension>
  <dimension name="Risk" type="data">
    <hierarchy name="H1">
      <level name="Level" sourceExpression="$Select(%source.RelativeHumidity&gt;=$Parameter(&quot;CrunchCo.HumidityForecast&quot;,&quot;ALERTTHRESHOLD&quot;):&quot;High&quot;,1:&quot;Below&quot;)" />
    </hierarchy>
  </dimension>
</cube>
}

}
