Class CrunchCo.SupplierOrderCube Extends %DeepSee.CubeDefinition
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="CrunchCoSupplierOrderCube" sourceClass="CrunchCo.OrderKpiFact">
  <dimension name="Supplier" type="data">
    <hierarchy name="H1">
      <level name="Id" sourceProperty="SupplierId" />
    </hierarchy>
  </dimension>
  <dimension name="Delivery" type="data">
    <hierarchy name="H1">
      <level name="Status" sourceProperty="DeliveryStatus" />
    </hierarchy>
  </dimension>
  <dimension name="RateScope" type="data">
    <hierarchy name="H1">
      <level name="Status" sourceExpression="$Select((%source.DeliveryStatus=&quot;OnTime&quot;)!(%source.DeliveryStatus=&quot;Late&quot;):&quot;Completed&quot;,1:&quot;Excluded&quot;)" />
    </hierarchy>
  </dimension>
</cube>
}

}
