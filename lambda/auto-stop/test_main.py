"""Unit tests for auto-stop Lambda."""

import json
import pytest
from unittest.mock import patch, MagicMock
from auto_stop import handler


@pytest.fixture
def mock_ec2():
    with patch("auto_stop.ec2") as mock:
        yield mock


def test_no_running_instances(mock_ec2):
    mock_ec2.describe_instances.return_value = {"Reservations": []}
    result = handler({}, None)
    assert result["statusCode"] == 200
    body = json.loads(result["body"])
    assert body["message"] == "No running instances to stop"


def test_stops_running_instances(mock_ec2):
    mock_ec2.describe_instances.return_value = {
        "Reservations": [
            {
                "Instances": [
                    {"InstanceId": "i-123"},
                    {"InstanceId": "i-456"},
                ]
            }
        ]
    }
    mock_ec2.stop_instances.return_value = {
        "StoppingInstances": [
            {"InstanceId": "i-123"},
            {"InstanceId": "i-456"},
        ]
    }
    result = handler({}, None)
    assert result["statusCode"] == 200
    body = json.loads(result["body"])
    assert len(body["stopped"]) == 2
    mock_ec2.stop_instances.assert_called_once_with(
        InstanceIds=["i-123", "i-456"], Force=False
    )


def test_client_error(mock_ec2):
    mock_ec2.describe_instances.side_effect = __import__("botocore").exceptions.ClientError(
        {"Error": {"Code": "500", "Message": "Test error"}}, "DescribeInstances"
    )
    result = handler({}, None)
    assert result["statusCode"] == 500
